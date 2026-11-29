#include "characters/characters.h"
namespace hb { const ThemeDef& ThemeAt(int) { static const ThemeDef theme = yae_miko::MakeTheme(); return theme; } }
