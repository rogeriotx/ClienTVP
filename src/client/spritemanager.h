/*
 * Copyright (c) 2010-2017 OTClient <https://github.com/edubart/otclient>
 *
 * Permission is hereby granted, free of charge, to any person obtaining a copy
 * of this software and associated documentation files (the "Software"), to deal
 * in the Software without restriction, including without limitation the rights
 * to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
 * copies of the Software, and to permit persons to whom the Software is
 * furnished to do so, subject to the following conditions:
 *
 * The above copyright notice and this permission notice shall be included in
 * all copies or substantial portions of the Software.
 *
 * THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
 * IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
 * FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
 * AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
 * LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
 * OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN
 * THE SOFTWARE.
 */

#ifndef SPRITEMANAGER_H
#define SPRITEMANAGER_H

#include "const.h"
#include <atomic>
#include <framework/core/declarations.h>
#include <framework/graphics/declarations.h>

//@bindsingleton g_sprites
class SpriteManager
{
public:
    SpriteManager();
	void init();

    void terminate();

    bool loadSpr(std::string file);
    void unload();

#ifdef WITH_ENCRYPTION
   /* void saveSpr(std::string fileName);
    void saveSpr64(std::string fileName);
    void encryptSprites(std::string fileName);
    void dumpSprites(std::string dir);*/
#endif

    uint32 getSignature() { return m_signature; }
    int getSpritesCount() { return m_spritesCountCasual; }

    ImagePtr getSpriteImage(int id);
    // sprite 32x32 original, mesmo com o HD ligado (o ThingType amplia o objeto inteiro)
    ImagePtr getSpriteImageBase(int id) { return getSpriteImageCasual(id); }
    int baseSpriteSize() const { return m_spriteSizeCasual; }
    bool isLoaded() { return m_loaded; }

    int spriteSize() const;
    float getOffsetFactor() {
        if (m_isHdMod) {
            return static_cast<float>(m_spriteSizeHd) / REFERENCE_SPRITE_SIZE;
        }
        else {
            return static_cast<float>(m_spriteSizeCasual) / REFERENCE_SPRITE_SIZE;
        }
    }
    void setHDMode(bool value);
    // fator do HD: 2 = 64x64, 3 = 96x96, 4 = 128x128 (gravado em config.otml como hdScale)
    void setHDScale(int factor);
    int getHDScale() { return m_hdFactor; }
    // sem const: o binder de Lua (luabinder) nao aceita metodos const
    bool isHdMod() { return m_isHdMod; }
    bool isHDAvailable() { return m_hdAvailable; }
    std::string getHDError() { return m_hdError; }
    int getHDMissingCount() { return 0; } // HD gerado na hora (xBRZ): nao existe mais .cwm faltando

private:

	static constexpr float REFERENCE_SPRITE_SIZE = 32.0f;
    static constexpr int DEFAULT_HD_FACTOR = 2; // 64x64 (96x96 testado: travava ao montar texturas)
    static constexpr const char* PATH_SPRITES = "/data/things/800/Tibia"; // pbOT server 8.00
    bool loadCasualSpr(std::string file);

    ImagePtr getSpriteImageCasual(int id);
    ImagePtr getSpriteImageHd(int id);
    std::atomic_bool m_loaded = false; // escrito pela thread de carregamento
    bool m_isHdMod = false;
    bool m_hdAvailable = false;
    std::atomic_bool m_hdRequested = false;
    std::string m_hdError;
    uint32 m_signature;
    int m_spritesCountCasual;
    int m_spritesOffset;
    int m_hdFactor = DEFAULT_HD_FACTOR;
    int m_spriteSizeHd = 32 * DEFAULT_HD_FACTOR;
    int m_spriteSizeCasual = 32;
    FileStreamPtr m_spritesFile;
    std::vector<std::vector<uint8_t>> m_sprites;
	std::future<bool> m_loadingFuture;
};

extern SpriteManager g_sprites;

#endif
