#include "checkout.h"
#include <inttypes.h>
#include <stdio.h>

int main(void) {
    const uint64_t amounts[] = {0, 99, 100};
    for (size_t i = 0; i < sizeof amounts / sizeof amounts[0]; i++) {
        uint64_t subtotal = amounts[i];
        uint64_t total = checkout_total(subtotal);
        int32_t trap = blood_last_trap_code();
        if (trap != 0) {
            fprintf(stderr, "结账失败，错误码 %" PRId32 "\n", trap);
            return 1;
        }
        printf("书款 %" PRIu64 " 元，实付 %" PRIu64 " 元\n", subtotal, total);
    }
    return 0;
}
