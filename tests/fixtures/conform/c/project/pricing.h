#ifndef PRICING_H
#define PRICING_H

#include <stdbool.h>

int clamp_qty(int qty, int limit);
int total_cents(int unit_cents, int qty, bool member);
int span_len(const int *start, const int *end);

#endif
