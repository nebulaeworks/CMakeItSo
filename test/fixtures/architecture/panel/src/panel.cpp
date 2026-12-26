#include "panel/panel.hpp"
#include "kit/card.h"

std::string panel::show() { return std::to_string(card_start()); }
