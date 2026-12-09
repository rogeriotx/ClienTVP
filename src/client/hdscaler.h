#ifndef HDSCALER_H
#define HDSCALER_H

#include <framework/graphics/declarations.h>
#include <framework/util/rect.h>

#include <functional>

// HD gerado na hora (substitui os Tibia*.cwm): amplia com xBRZ 2x o objeto inteiro,
// do mesmo jeito que o Tool/hd_pipeline.py fazia ao gerar o .cwm
// (margem de 2 px com borda repetida, alpha 0/255, cor espalhada nos transparentes,
// mascara de outfit presa nas cores do template).
namespace hdscaler
{
    // fator do xBRZ aceito aqui: 2 (64x64), 3 (96x96) ou 4 (128x128)
    constexpr int MIN_FACTOR = 2;
    constexpr int MAX_FACTOR = 4;

    // Amplia o retangulo 'region' de 'src' (RGBA) e grava em 'dst' na posicao 'dstPos'
    // (dst precisa ter espaco para region.size() * factor).
    void scaleRegion(const ImagePtr& src, const Rect& region, const ImagePtr& dst, const Point& dstPos, bool isMask, int factor);

    // Amplia uma imagem inteira (sprite solta: UISprite, exportacao).
    ImagePtr scaleImage(const ImagePtr& src, int factor, bool isMask = false);

    // Ampliacao sem filtro (cada pixel vira um bloco): instantanea, usada enquanto o xBRZ roda.
    void nearestRegion(const ImagePtr& src, const Rect& region, const ImagePtr& dst, const Point& dstPos, int factor);

    // Fila de ampliacao em threads separadas (1 a 3, conforme os nucleos da CPU).
    // O job nao pode mexer em nada do jogo: so em imagens proprias; para devolver o resultado,
    // use g_dispatcher.addEvent (roda na thread que monta as texturas).
    void submit(std::function<void()> job);
    // para as threads e descarta o que estiver na fila (chamar ao fechar o client)
    void shutdown();
}

#endif
