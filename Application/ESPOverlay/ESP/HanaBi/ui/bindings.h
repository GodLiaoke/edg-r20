#pragma once
#include <cstddef>
#include <cstdint>
namespace hb {
enum class ControlKind { Toggle, Integer, Number, Color, Rate };
struct Binding {
    const char *key, *label;
    int page;
    ControlKind kind;
    double minimum, maximum, step;
    double (*read)(int);
    void (*write)(int,double);
    int argument = 0;
    double Get() const { return read(argument); }
    void Set(double value) const;
};
const Binding* Bindings(size_t& count);
}
