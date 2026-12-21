def clamp(value, low, high):
    if value < low:
        return low
    if value > high:
        return high
    return value


def is_adult(age):
    return age >= 18


def total(prices):
    result = 0
    for price in prices:
        result = result + price
    return result
