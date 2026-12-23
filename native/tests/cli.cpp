#include "kotolia_core.h"
#include "network/stream.hpp"
#include "core.hpp"
#include <iostream>
#include <string>
#include <thread>
#include <fstream>
#include <atomic>
#include <chrono>

int main(int argc, char **argv) {
    if (argc != 2 && argc != 3 && argc != 5)
        return 2;
    std::string request;
    while (std::getline(std::cin, request)) {
        std::atomic<bool> done{false};
        std::thread sender;
        if (argc == 3)
            sender = std::thread([&] {
                std::ifstream input(argv[2], std::ios::binary);
                if (kt::J::parse(request).value("rangeLength", 0LL) > 0) {
                    while (!done && kt::stream_name() != "fixture")
                        std::this_thread::sleep_for(std::chrono::milliseconds(10));
                    while (!done) {
                        auto part = kt::stream_range("fixture");
                        if (part.value("done", false)) break;
                        int64_t start = part.at("start");
                        if (start < 0) continue;
                        std::vector<uint8_t> data(part.at("count").get<int>());
                        input.clear();
                        input.seekg(start);
                        input.read(reinterpret_cast<char *>(data.data()), data.size());
                        if (kt_stream_push("fixture", data.data(), int(input.gcount())) != 1) break;
                    }
                    return;
                }
                unsigned char buffer[8192];
                while (!done) {
                    input.read(reinterpret_cast<char *>(buffer), sizeof(buffer));
                    auto n = int(input.gcount());
                    while (!done && kt_stream_push("fixture", buffer, n) != 1)
                        std::this_thread::sleep_for(std::chrono::milliseconds(20));
                    if (!n)
                        break;
                }
            });
        auto *response = argc == 5 ? kt_call_media(argv[1], request.c_str(), std::stoi(argv[2]),
                                                  std::stoll(argv[3]), std::stoll(argv[4]))
                                   : kt_call(argv[1], request.c_str());
        done = true;
        if (sender.joinable())
            sender.join();
        std::cout << response << std::endl;
        kt_free(response);
    }
}
