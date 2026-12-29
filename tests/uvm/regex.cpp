#include <limits.h>
#include <regex.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <svdpi.h>

extern "C" {
enum { M_UVM_INFO, M_UVM_WARNING, M_UVM_ERROR, M_UVM_FATAL };
enum { M_UVM_NONE = 0, M_UVM_LOW = 100 };

int int_str_max(int radix) {
    if (radix < 2) return 0;
    int digits = 1;
    for (int value = INT_MAX; value >= radix; value /= radix) ++digits;
    return digits;
}

// UVM 1.2 calls the simulator's report hook from uvm_regex.cc.
void m_uvm_report_dpi(int severity, char* id, char* message, int, char* file, int line) {
    const char* level = severity == M_UVM_INFO ? "INFO" : severity == M_UVM_WARNING ? "WARNING" :
                        severity == M_UVM_ERROR ? "ERROR" : "FATAL";
    fprintf(stderr, "UVM_%s %s(%d) [%s] %s\n", level, file, line, id, message);
}

#define UVM_DPI__H
#include "uvm_regex.cc"
#undef UVM_DPI__H

// UVM 1.2 puts these in uvm_svcmd_dpi.c alongside VPI-only argv handling.
regex_t* uvm_dpi_regcomp(const char* pattern) {
    auto* compiled = new regex_t{};
    if (regcomp(compiled, pattern, REG_EXTENDED | REG_NOSUB) == 0) return compiled;
    delete compiled;
    return nullptr;
}

int uvm_dpi_regexec(regex_t* compiled, const char* text) {
    return compiled ? regexec(compiled, text, 0, nullptr, 0) : REG_NOMATCH;
}

void uvm_dpi_regfree(regex_t* compiled) {
    if (!compiled) return;
    regfree(compiled);
    delete compiled;
}
}
