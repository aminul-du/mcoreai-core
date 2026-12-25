#include <cstdint>
#include <cstring>

extern "C" {
    int32_t mcoreai_verify_and_load_pte(const char* pte_path, const char* expected_sha256) {
        if (!pte_path || !expected_sha256 || std::strlen(expected_sha256) != 64) {
            return -1;
        }
        return 0;
    }
}
