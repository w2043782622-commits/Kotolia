#pragma once

// Loopback-only, one short-lived capability per download. No remote fetching,
// path traversal or arbitrary file serving: only the active plan is addressable.
#include "preview_cache.hpp"
#include <arpa/inet.h>
#include <poll.h>
#include <strings.h>
#include <cctype>
#include <sys/socket.h>
#include <sys/time.h>
#include <thread>

namespace kt {
class PreviewServer {
    static constexpr int block = PreviewCache::block;
    struct Socket {
        int fd = -1;
        ~Socket() {
            if (fd >= 0)
                close(fd);
        }
        bool sendAll(const void *data, size_t size) {
            auto p = static_cast<const uint8_t *>(data);
            while (size) {
    #ifdef MSG_NOSIGNAL
                auto n = send(fd, p, size, MSG_NOSIGNAL);
    #else
                auto n = send(fd, p, size, 0);
    #endif
                if (n <= 0)
                    return false;
                p += n;
                size -= n;
            }
            return true;
        }
    };

    PreviewCache &cache;
    string route;
    Socket listener;
    std::vector<std::thread> workers;

public:
    explicit PreviewServer(PreviewCache &cache) : cache(cache) {}
    ~PreviewServer() {
        cache.stop();
        for (auto &thread : workers)
            if (thread.joinable())
                thread.join();
    }

    string start(const string &token, const string &resource) {
        route = "/" + token + "/";
        listener.fd = socket(AF_INET, SOCK_STREAM, 0);
        sockaddr_in endpoint{};
        endpoint.sin_family = AF_INET;
        endpoint.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
        socklen_t size = sizeof(endpoint);
        require(listener.fd >= 0 && bind(listener.fd, reinterpret_cast<sockaddr *>(&endpoint), size) == 0 &&
                    getsockname(listener.fd, reinterpret_cast<sockaddr *>(&endpoint), &size) == 0 &&
                    listen(listener.fd, 16) == 0 && fcntl(listener.fd, F_SETFL, O_NONBLOCK) == 0,
                "Unable to start playback cache", "preview_start_failed");
        for (int i = 0; i < 5; ++i)
            workers.emplace_back([this] { serve(); });
        return "http://127.0.0.1:" + std::to_string(ntohs(endpoint.sin_port)) + route + resource;
    }

private:
    void serve() {
        while (!cache.closed()) {
            pollfd p{listener.fd, POLLIN, 0};
            if (poll(&p, 1, 150) <= 0)
                continue;
            Socket client{accept(listener.fd, nullptr, nullptr)};
            if (client.fd < 0)
                continue;
            fcntl(client.fd, F_SETFL, 0);
#ifdef SO_NOSIGPIPE
            int yes = 1;
            setsockopt(client.fd, SOL_SOCKET, SO_NOSIGPIPE, &yes, sizeof(yes));
#endif
            timeval timeout{4, 0};
            setsockopt(client.fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, sizeof(timeout));
            setsockopt(client.fd, SOL_SOCKET, SO_SNDTIMEO, &timeout, sizeof(timeout));
            try {
                respond(client);
            } catch (...) {
                static constexpr char error[] =
                    "HTTP/1.1 404 Not Found\r\nConnection: close\r\nContent-Length: 0\r\n\r\n";
                client.sendAll(error, sizeof(error) - 1);
            }
        }
    }
    void respond(Socket &client) {
        string request;
        while (request.find("\r\n\r\n") == string::npos) {
            char buf[2048];
            auto n = recv(client.fd, buf, sizeof(buf), 0);
            require(n > 0 && request.size() < 16384, "request");
            request.append(buf, n);
        }
        std::istringstream lines(request);
        string method, path, protocol;
        lines >> method >> path >> protocol;
        lines.ignore(16384, '\n');
        require((method == "GET" || method == "HEAD") && path.rfind(route, 0) == 0, "route");
        path.erase(0, route.size());
        const bool captions = path.rfind("captions/", 0) == 0;
        if (captions) path.erase(0, 9);
        string body, type;
        cache.resolve(path, captions, body, type);
        const auto length = cache.size();
        int64_t size = length ? length : int64_t(body.size()), from = 0, to = size - 1;
        string line;
        bool range = false;
        while (std::getline(lines, line)) {
            if (line == "\r")
                break;
            if (strncasecmp(line.c_str(), "Range: bytes=", 13) != 0)
                continue;
            auto dash = line.find('-', 13);
            require(dash != string::npos, "range");
            if (dash == 13) {
                auto suffix = std::stoll(line.substr(14));
                require(suffix > 0, "range");
                from = std::max<int64_t>(0, size - suffix);
            } else {
                from = std::stoll(line.substr(13, dash - 13));
                if (dash + 1 < line.size() && std::isdigit(static_cast<unsigned char>(line[dash + 1])))
                    to = std::min<int64_t>(to, std::stoll(line.substr(dash + 1)));
            }
            range = true;
        }
        if (from < 0 || from > to) {
            string res = "HTTP/1.1 416 Range Not Satisfiable\r\nContent-Range: bytes */" +
                         std::to_string(size) + "\r\nContent-Length: 0\r\nConnection: close\r\n\r\n";
            client.sendAll(res.data(), res.size());
            return;
        }
        string head = range ? "HTTP/1.1 206 Partial Content\r\nContent-Range: bytes " + std::to_string(from) +
                                  "-" + std::to_string(to) + "/" + std::to_string(size) + "\r\n"
                            : "HTTP/1.1 200 OK\r\n";
        head +=
            "Connection: close\r\nCache-Control: no-store\r\nAccept-Ranges: bytes\r\nContent-Type: " + type +
            "\r\nContent-Length: " + std::to_string(to - from + 1) + "\r\n\r\n";
        if (!client.sendAll(head.data(), head.size()) || method == "HEAD")
            return;
        if (!length) {
            client.sendAll(body.data() + from, to - from + 1);
            return;
        }
        std::vector<char> buf(65536);
        while (!cache.closed() && from <= to) {
            const int index = int(from / block);
            size_t n = std::min<int64_t>({int64_t(buf.size()), to - from + 1, block - (from % block)});
            if (!cache.read(index, from, captions, buf.data(), n)) return;
            if (!client.sendAll(buf.data(), n))
                return;
            from += n;
        }
    }
};
} // namespace kt
