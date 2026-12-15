// Copyright 2026 CoreIntuition
//
// Licensed under the Apache License, Version 2.0 (the "License");
// you may not use this file except in compliance with the License.
// You may obtain a copy of the License at
//
//     http://www.apache.org/licenses/LICENSE-2.0
//
// Unless required by applicable law or agreed to in writing, software
// distributed under the License is distributed on an "AS IS" BASIS,
// WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
// See the License for the specific language governing permissions and
// limitations under the License.
//
// Lightweight CMake shim for bazel::tools::cpp::runfiles::Runfiles.

#ifndef TOOLS_CPP_RUNFILES_RUNFILES_H_
#define TOOLS_CPP_RUNFILES_RUNFILES_H_

#include <cstdlib>
#include <filesystem>
#include <memory>
#include <string>
#include <vector>

namespace bazel {
namespace tools {
namespace cpp {
namespace runfiles {

class Runfiles {
 public:
  static Runfiles* CreateForTest(std::string* /*error*/ = nullptr) {
    return new Runfiles();
  }

  static Runfiles* Create(const std::string& /*argv0*/,
                          std::string* /*error*/ = nullptr) {
    return new Runfiles();
  }

  std::string Rlocation(const std::string& path) const {
    namespace fs = std::filesystem;
    if (fs::exists(path)) {
      return path;
    }
    std::string stripped = path;
    for (const char* prefix : {"coreintnpu_hw/", "_main/"}) {
      size_t len = std::char_traits<char>::length(prefix);
      if (stripped.rfind(prefix, 0) == 0) {
        stripped = stripped.substr(len);
        break;
      }
    }
    std::vector<std::string> roots;
    for (const char* env_var : {"COREINTNPU_RUNFILES_ROOTS", "TEST_SRCDIR", "RUNFILES_DIR"}) {
      if (const char* v = std::getenv(env_var)) {
        std::string s(v);
        size_t start = 0;
        while (start <= s.size()) {
          size_t colon = s.find(':', start);
          std::string part = (colon == std::string::npos) ? s.substr(start) : s.substr(start, colon - start);
          if (!part.empty()) {
            roots.push_back(part);
          }
          if (colon == std::string::npos) break;
          start = colon + 1;
        }
      }
    }
    for (const auto& root : roots) {
      for (const auto& rel : {path, stripped}) {
        fs::path candidate = fs::path(root) / rel;
        if (fs::exists(candidate)) {
          return candidate.string();
        }
      }
    }
    return stripped;
  }
};

}  // namespace runfiles
}  // namespace cpp
}  // namespace tools
}  // namespace bazel

#endif  // TOOLS_CPP_RUNFILES_RUNFILES_H_
