#include "sakura_policy.h"
#include <cassert>
#include <iostream>

int main() {
    assert(sakura_force_native_sandbox("com.tencent.tmgp.dfm"));
    assert(!sakura_force_native_sandbox(nullptr));
    assert(!sakura_force_native_sandbox("com.tencent.tmgp.dfm.helper"));
    assert(!sakura_force_native_sandbox("example.other"));
    std::cout << "FORCED SANDBOX PASS: com.tencent.tmgp.dfm is fail-closed; unrelated apps unchanged\n";
}
