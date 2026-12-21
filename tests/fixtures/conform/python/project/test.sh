#!/bin/sh
# The fixture's test command: exit 0 when every assertion holds.
exec python3 -B -s test_calc.py
