#include <cstdint>
#include <string_view>

extern "C" std::int32_t g4_exchange(const char* label, std::int32_t delta, std::int32_t* value,
                                    const char** reply) {
    if (!label || std::string_view(label) != "probe") return 0;
    *value += delta;
    *reply = "accepted";
    return 1;
}

extern "C" std::uint64_t probe_constant() {
    return UINT64_C(0x8123456789abcdef);
}

extern "C" std::int8_t probe_stack(std::int8_t smallValue, std::uint16_t mediumValue, std::int32_t delta,
                                   std::uint64_t wide, const char* label, std::uint8_t flag,
                                   std::int16_t negative, std::uint32_t number, std::uint64_t* result) {
    if (smallValue != -7 || mediumValue != 65530 || delta != -12 || wide != probe_constant() ||
        !label || std::string_view(label) != "stack" || flag != 1 || negative != -300 || number != 4000000000u)
        return 0;
    *result = wide ^ number;
    return -42;
}
