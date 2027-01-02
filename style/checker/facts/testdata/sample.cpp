#include <initializer_list>

#include <other.h>

#include "sample.h"

template <typename T>
concept Small = sizeof(T) < 4;

template <template <class> class Holder_T, unsigned long N, Small small_T>
struct Wrap {};

struct Pair { int first; int second; };
struct Base { virtual void run() {} };
struct Derived : Base { void run() {} };

using Mine = other::Handle;
other::Ticks now();

template <class value_T>
value_T twice(value_T value) {
    auto copy = value;
    for (int i = 0; i < 2; ++i) {}
    return copy;
}

#define DECLARE_I int i = 0

void work() {
    DECLARE_I;
    auto number = twice(1) + twice(2L);
    auto [left, right] = Pair{1, 2};
    for (int k : {1, 2}) {}
    auto call = [total = number] { return total; };
    for (int i = 0, j = 0; i < 2; ++i) {}
    int
        k = left;
}

using Count = int;

void count() {
    auto amount = Count{};
    auto [i, last] = Pair{amount, 2};
}
