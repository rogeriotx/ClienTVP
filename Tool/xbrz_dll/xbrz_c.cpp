// Wrapper C do xBRZ 1.9 para o hd_pipeline.py (ctypes).
// Compilar com Tool/xbrz_dll/build.bat -> Tool/xbrz_dll/xbrz.dll (64 bits, igual ao Python).
// xBRZ e GPL-3: use so como ferramenta para gerar as sprites, nao ligue no client.
#include "../xBRZ_1.9/xbrz.h"
#include <cstdint>

extern "C" __declspec(dllexport) int xbrz_scale_bgra(int factor, const uint32_t* src, uint32_t* trg, int width, int height)
{
    if (factor < 2 || factor > xbrz::SCALE_FACTOR_MAX || !src || !trg || width <= 0 || height <= 0)
        return 0;
    // pixels em BGRA (little-endian) = 0xAARRGGBB, o "argb" do xBRZ
    xbrz::scale(static_cast<size_t>(factor), src, trg, width, height, xbrz::ColorFormat::argbUnbuffered);
    return 1;
}
