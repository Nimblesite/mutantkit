from calc import clamp, is_adult, total

assert clamp(5, 0, 10) == 5
assert clamp(-1, 0, 10) == 0
assert clamp(11, 0, 10) == 10
assert is_adult(30)
assert not is_adult(3)
assert total([1, 2, 3]) == 6
