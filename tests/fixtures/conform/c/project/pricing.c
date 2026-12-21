#include "pricing.h"

int clamp_qty(int qty, int limit) {
    if (qty < 0) {
        return 0;
    }
    if (qty > limit) {
        return limit;
    }
    return qty;
}

int total_cents(int unit_cents, int qty, bool member) {
    int subtotal = unit_cents * qty;
    if (member && subtotal >= 1000) {
        return subtotal - 100;
    }
    return subtotal;
}

int span_len(const int *start, const int *end) {
    return (int)(end - start);
}
