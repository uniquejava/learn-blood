#include <stdint.h>

uint64_t shipping_fee(uint64_t subtotal) {
    return subtotal >= 100 ? 0 : 6;
}
