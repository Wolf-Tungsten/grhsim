namespace {
int calls;
int last;
}

extern "C" void record_data(int payload) {
    ++calls;
    last = payload;
}

extern "C" int last_sample() {
    return calls * 16 + last;
}

extern "C" int project(int word_data, signed char byte_data, unsigned char bit_data) {
    return word_data * 32 + byte_data * 2 + bit_data;
}
