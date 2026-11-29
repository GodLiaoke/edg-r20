static const char *kCSecret = "HIKARI20_PROBE_SECRET_C";

unsigned long hikari_c_probe(unsigned long value)
{
    return value ^ kCSecret[3];
}
