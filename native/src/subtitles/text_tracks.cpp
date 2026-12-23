#include "text_tracks.hpp"
#include "network/hls.hpp"
#include <algorithm>
#include <cctype>
#include <regex>
#include <set>
#include <sstream>

namespace kt {
string track_language(string tag) {
    tag = tag.substr(0, tag.find_first_of("-_"));
    for (char &c : tag) c = char(std::tolower((unsigned char)c));
    if (tag == "chi" || tag == "zho" || tag == "cmn") return "zh";
    if (tag == "eng") return "en";
    if (tag == "jpn") return "ja";
    if (tag == "und" || tag.size() > 3) return "";
    return tag;
}

J caption_plan(const J &q) {
    const auto lang = track_language(str(q, "target"));
    auto tracks = q.value("tracks", J::array());
    if (q.contains("content")) {
        const auto body = str(q,"content");
        if (body.rfind("#EXTM3U",0) != 0) return {};
        auto plan = playlist(body, true);
        if (plan.contains("parts")) {
            if (plan.value("live",true) || plan["parts"].size() > 512) return {};
            for (const auto &p : plan["parts"])
                if (!str(p,"key").empty() || p.value("boundary",false)) return {};
            return plan;
        }
        tracks = plan.value("subtitleTracks", J::array());
    }
    auto score = [&](const J &track) {
        return (track_language(str(track,"language")) == lang ? 4 : 0) + track.value("default",0);
    };
    std::stable_sort(tracks.begin(), tracks.end(), [&](const J &a,const J &b) { return score(a) > score(b); });
    return {{"tracks", tracks}};
}

namespace {
int64_t stamp(const std::ssub_match &s) {
    string text = s.str();
    std::replace(text.begin(), text.end(), ',', '.');
    std::istringstream in(text);
    int64_t total = 0;
    string token;
    while (std::getline(in,token,':')) {
        if (token.find('.') != string::npos) return total * 60000 + int64_t(std::stod(token) * 1000 + .5);
        total = total * 60 + std::stoll(token);
    }
    return -1;
}
string clean(string text) {
    static const std::regex style(R"(<[^<>\n]{1,200}>|\{\\[^{}\n]{1,200}\})");
    text = std::regex_replace(text, style, "");
    for (const auto &pair : {std::pair<string,string>{"\\N","\n"},{"\\n","\n"},{"&lt;","<"},{"&gt;",">"},{"&amp;","&"}}) {
        size_t i = 0;
        while ((i = text.find(pair.first,i)) != string::npos) {
            text.replace(i,pair.first.size(),pair.second);
            i += pair.second.size();
        }
    }
    return text;
}
} // namespace

J external_text(const J &q) {
    static const string clock = R"((\d{1,4}:\d\d(?::\d\d)?[.,]\d{2,3}))";
    static const std::regex timing("^" + clock + "[ \\t]*-->[ \\t]*" + clock);
    static const std::regex ass("^Dialogue: [^,]*," + clock + "," + clock + ",(?:[^,]*,){6}");
    static const std::regex mapLocal("LOCAL:" + clock), mapTicks("MPEGTS:([0-9]{1,12})");
    auto lang = track_language(str(q,"language"));
    J rows = J::array();
    std::set<std::tuple<int64_t,int64_t,string>> seen;
    int64_t base = 0, origin = 0;
    bool mapped = false;
    size_t total = 0;
    for (const auto &part : q.at("segments")) {
        auto data = str(part,"content");
        if ((total += data.size()) > 8*1024*1024 || data.find('\0') != string::npos) return {};
        if (data.rfind("\xef\xbb\xbf",0) == 0) data.erase(0,3);
        std::istringstream lines(data);
        string line;
        std::smatch m, ticks;
        int64_t delta = 0;
        bool first = true;
        while (std::getline(lines,line)) {
            if (line.size() > 16384) return {};
            if (line.rfind("X-TIMESTAMP-MAP",0) == 0 && std::regex_search(line,m,mapLocal) &&
                std::regex_search(line,ticks,mapTicks)) {
                int64_t offset = std::stoll(ticks[1]) / 90 - stamp(m[1]);
                if (!mapped) { origin = offset - base; mapped = true; }
                delta = offset - origin;
                continue;
            }
            const bool dialogue = line.rfind("Dialogue:",0) == 0;
            if (!std::regex_search(line,m,dialogue ? ass : timing)) continue;
            auto start = stamp(m[1]), end = stamp(m[2]);
            if (!mapped && first && start < base && end <= part.value("duration",0) + 1000) delta = base;
            first = false;
            start += delta;
            end += delta;
            string text;
            if (dialogue) text = m.suffix();
            else while (std::getline(lines,line)) {
                if (!line.empty() && line.back() == '\r') line.pop_back();
                if (line.empty()) break;
                if (text.size()+line.size() > 16384) return {};
                if (!text.empty()) text += "\n";
                text += line;
            }
            text = clean(text);
            if (start < 0 || end <= start || end > 86400000 || text.find_first_not_of(" \r\n\t") == string::npos ||
                !seen.emplace(start,end,text).second) continue;
            if (rows.size() >= 50000) return {};
            rows.push_back({{"start",start},{"end",end},{"text",text},{"lang",lang.empty() ? "" : "track:"+lang}});
        }
        base += part.value("duration",0);
    }
    std::stable_sort(rows.begin(),rows.end(),[](const auto &a,const auto &b) { return a["start"] < b["start"]; });
    return rows;
}
} // namespace kt
