#include "panel/panel.hpp"
#include <cstdio>

int main() { return std::puts(panel::show().c_str()) < 0; }
