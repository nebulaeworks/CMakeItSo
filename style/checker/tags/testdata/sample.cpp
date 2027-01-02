#include <cstddef>
#define KIT_MAX(a, b) ((a) > (b) ? (a) : (b))
namespace kit_core::detail {
template <typename T, class Key_T, int N> concept Sized = requires(T value, T *other) {
    value.size();
    other->clear();
    swap(value, value);
    T::make();
};
class Widget {
  public:
    Widget();
    ~Widget();
    bool operator==(const Widget &) const;
    int widgetCount(int, int frob_index) const;
  private:
    int m_size = 0;
};
Widget::Widget() {}
enum class Mode { SLOW, FAST };
using Alias = Widget;
static int total(int argc) {
    for (int i = 0; i < argc; ++i) {}
    return [](int x) { return x; }(argc);
}
}
template <typename T, class Key_T, int N, int Depth_V> void fill(T t);
