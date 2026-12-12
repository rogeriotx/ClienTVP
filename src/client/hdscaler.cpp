#include "hdscaler.h"

#include <framework/graphics/image.h>
#include <framework/graphics/xbrz/xbrz.h>

#include <algorithm>
#include <condition_variable>
#include <cstdint>
#include <deque>
#include <mutex>
#include <thread>
#include <vector>

namespace
{
    constexpr int PAD = 2;          // margem em px (tamanho original), igual ao --pad do hd_pipeline
    constexpr int BLEED_PASSES = 4; // igual ao bleed_colors do hd_pipeline

    struct Rgb { int r, g, b; };

    const Rgb TEMPLATE_COLORS[] = { {255, 255, 0}, {255, 0, 0}, {0, 255, 0}, {0, 0, 255} };

    inline uint32_t toArgb(const uint8_t* p)
    {
        if (p[3] == 0)
            return 0;
        return (uint32_t(p[3]) << 24) | (uint32_t(p[0]) << 16) | (uint32_t(p[1]) << 8) | uint32_t(p[2]);
    }

    // Pinta o RGB dos transparentes com a media dos vizinhos opacos (alpha continua 0):
    // com mipmap/filtro a borda mistura com essa cor em vez de preto.
    void bleedColors(std::vector<uint32_t>& img, int w, int h)
    {
        std::vector<uint8_t> known(img.size());
        for (size_t i = 0; i < img.size(); ++i)
            known[i] = (img[i] >> 24) != 0;

        std::vector<uint32_t> next;
        std::vector<uint8_t> nextKnown;
        for (int pass = 0; pass < BLEED_PASSES; ++pass) {
            next = img;
            nextKnown = known;
            bool changed = false;
            for (int y = 0; y < h; ++y) {
                for (int x = 0; x < w; ++x) {
                    int i = y * w + x;
                    if (known[i])
                        continue;
                    int r = 0, g = 0, b = 0, n = 0;
                    for (int dy = -1; dy <= 1; ++dy) {
                        int yy = y + dy;
                        if (yy < 0 || yy >= h)
                            continue;
                        for (int dx = -1; dx <= 1; ++dx) {
                            int xx = x + dx;
                            if ((dx == 0 && dy == 0) || xx < 0 || xx >= w)
                                continue;
                            int j = yy * w + xx;
                            if (!known[j])
                                continue;
                            uint32_t c = img[j];
                            r += (c >> 16) & 0xFF;
                            g += (c >> 8) & 0xFF;
                            b += c & 0xFF;
                            ++n;
                        }
                    }
                    if (n == 0)
                        continue;
                    next[i] = (uint32_t((r + n / 2) / n) << 16) | (uint32_t((g + n / 2) / n) << 8) | uint32_t((b + n / 2) / n); // alpha 0
                    nextKnown[i] = 1;
                    changed = true;
                }
            }
            img.swap(next);
            known.swap(nextKnown);
            if (!changed)
                break;
        }
        // transparentes que ficaram longe de tudo: preto
        for (size_t i = 0; i < img.size(); ++i)
            if (!known[i])
                img[i] = 0;
    }
}

namespace hdscaler
{

void scaleRegion(const ImagePtr& src, const Rect& region, const ImagePtr& dst, const Point& dstPos, bool isMask, int factor)
{
    const int rw = region.width(), rh = region.height();
    if (!src || !dst || rw <= 0 || rh <= 0 || src->getBpp() != 4 || dst->getBpp() != 4)
        return;
    factor = std::clamp(factor, MIN_FACTOR, MAX_FACTOR);

    const int w = rw + 2 * PAD, h = rh + 2 * PAD;
    const int x0 = region.left(), y0 = region.top();

    // canvas com margem = borda repetida (senao o xBRZ arredonda os cantos dos pisos e abre buracos nas quinas)
    std::vector<uint32_t> in(size_t(w) * h);
    for (int y = 0; y < h; ++y) {
        int sy = y0 + std::clamp(y - PAD, 0, rh - 1);
        for (int x = 0; x < w; ++x) {
            int sx = x0 + std::clamp(x - PAD, 0, rw - 1);
            in[size_t(y) * w + x] = toArgb(src->getPixel(sx, sy));
        }
    }

    const int W = w * factor, H = h * factor;
    std::vector<uint32_t> out(size_t(W) * H);
    xbrz::scale(factor, in.data(), out.data(), w, h, xbrz::ColorFormat::argbUnbuffered);

    if (isMask) {
        // mascara de outfit: so as cores puras do template + transparente (senao a pintura do outfit borra)
        std::vector<Rgb> palette;
        bool tooMany = false;
        for (int y = 0; y < rh && !tooMany; ++y) {
            for (int x = 0; x < rw; ++x) {
                const uint8_t* p = src->getPixel(x0 + x, y0 + y);
                if (p[3] == 0)
                    continue;
                Rgb c{ p[0], p[1], p[2] };
                if (std::none_of(palette.begin(), palette.end(), [&](const Rgb& q) { return q.r == c.r && q.g == c.g && q.b == c.b; })) {
                    palette.push_back(c);
                    if (palette.size() > 8) { tooMany = true; break; }
                }
            }
        }
        if (palette.empty() || tooMany)
            palette.assign(std::begin(TEMPLATE_COLORS), std::end(TEMPLATE_COLORS));
        else // mesma ordem do np.unique do hd_pipeline: no empate de distancia vence a mesma cor
            std::sort(palette.begin(), palette.end(), [](const Rgb& a, const Rgb& b) {
                return a.r != b.r ? a.r < b.r : (a.g != b.g ? a.g < b.g : a.b < b.b);
            });

        for (uint32_t& c : out) {
            if ((c >> 24) < 128) {
                c = 0;
                continue;
            }
            int r = (c >> 16) & 0xFF, g = (c >> 8) & 0xFF, b = c & 0xFF;
            const Rgb* best = &palette[0];
            int bestD = INT32_MAX;
            for (const Rgb& q : palette) {
                int d = (r - q.r) * (r - q.r) + (g - q.g) * (g - q.g) + (b - q.b) * (b - q.b);
                if (d < bestD) { bestD = d; best = &q; }
            }
            c = 0xFF000000u | (uint32_t(best->r) << 16) | (uint32_t(best->g) << 8) | uint32_t(best->b);
        }
    } else {
        // Tibia.otfi transparency: false -> alpha 0/255
        for (uint32_t& c : out)
            c = ((c >> 24) >= 128) ? (c | 0xFF000000u) : (c & 0x00FFFFFFu);
        bleedColors(out, W, H);
    }

    // recorta a margem e grava RGBA no destino
    const int P = PAD * factor;
    const int ow = rw * factor, oh = rh * factor;
    for (int y = 0; y < oh; ++y) {
        for (int x = 0; x < ow; ++x) {
            uint32_t c = out[size_t(y + P) * W + (x + P)];
            uint8_t* d = dst->getPixel(dstPos.x + x, dstPos.y + y);
            d[0] = (c >> 16) & 0xFF;
            d[1] = (c >> 8) & 0xFF;
            d[2] = c & 0xFF;
            d[3] = (c >> 24) & 0xFF;
        }
    }
}

void nearestRegion(const ImagePtr& src, const Rect& region, const ImagePtr& dst, const Point& dstPos, int factor)
{
    const int rw = region.width(), rh = region.height();
    if (!src || !dst || rw <= 0 || rh <= 0 || src->getBpp() != 4 || dst->getBpp() != 4)
        return;
    factor = std::clamp(factor, MIN_FACTOR, MAX_FACTOR);
    for (int y = 0; y < rh * factor; ++y) {
        for (int x = 0; x < rw * factor; ++x) {
            const uint8_t* s = src->getPixel(region.left() + x / factor, region.top() + y / factor);
            uint8_t* d = dst->getPixel(dstPos.x + x, dstPos.y + y);
            d[0] = s[0]; d[1] = s[1]; d[2] = s[2]; d[3] = s[3];
        }
    }
}

namespace
{
    struct Pool
    {
        std::mutex mutex;
        std::condition_variable cv;
        std::deque<std::function<void()>> queue;
        std::vector<std::thread> threads;
        bool stopping = false;

        void start()
        {
            unsigned cores = std::thread::hardware_concurrency();
            // deixa nucleos livres para a thread do jogo e a de desenho
            int n = std::clamp(cores > 2 ? int(cores) - 2 : 1, 1, 3);
            for (int i = 0; i < n; ++i)
                threads.emplace_back([this] { loop(); });
        }

        void loop()
        {
            for (;;) {
                std::function<void()> job;
                {
                    std::unique_lock<std::mutex> lock(mutex);
                    cv.wait(lock, [this] { return stopping || !queue.empty(); });
                    if (stopping)
                        return;
                    job = std::move(queue.front());
                    queue.pop_front();
                }
                try {
                    job();
                } catch (...) {
                }
            }
        }
    };

    Pool g_pool;
}

void submit(std::function<void()> job)
{
    {
        std::lock_guard<std::mutex> lock(g_pool.mutex);
        if (g_pool.stopping)
            return;
        if (g_pool.threads.empty())
            g_pool.start();
        g_pool.queue.push_back(std::move(job));
    }
    g_pool.cv.notify_one();
}

void shutdown()
{
    std::deque<std::function<void()>> dropped;
    {
        std::lock_guard<std::mutex> lock(g_pool.mutex);
        g_pool.stopping = true;
        dropped.swap(g_pool.queue);
    }
    g_pool.cv.notify_all();
    for (auto& t : g_pool.threads)
        if (t.joinable())
            t.join();
    g_pool.threads.clear();
    dropped.clear(); // solta as referencias dos jobs aqui, na thread que esta fechando o client
}

ImagePtr scaleImage(const ImagePtr& src, int factor, bool isMask)
{
    if (!src)
        return nullptr;
    factor = std::clamp(factor, MIN_FACTOR, MAX_FACTOR);
    ImagePtr dst(new Image(src->getSize() * factor));
    scaleRegion(src, Rect(Point(0, 0), src->getSize()), dst, Point(0, 0), isMask, factor);
    return dst;
}

}
