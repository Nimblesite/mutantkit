#include <assert.h>
#include "pricing.h"

int main(void) {
    // Deliberately avoid exact boundaries (0, limit, 1000) so boundary mutants survive cleanly.
    assert(clamp_qty(-5, 10) == 0);
    assert(clamp_qty(4, 10) == 4);
    assert(clamp_qty(20, 10) == 10);

    assert(total_cents(300, 2, true) == 600);
    assert(total_cents(300, 5, false) == 1500);
    assert(total_cents(300, 5, true) == 1400);

    int buf[5] = {0, 1, 2, 3, 4};
    assert(span_len(&buf[1], &buf[4]) == 3);
    return 0;
}
