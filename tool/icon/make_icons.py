"""產生上帳了的 App 圖示（Android：階段 14；iOS：階段 17）。

用法（在專案根目錄）：
    python3 -I tool/icon/make_icons.py

畫出「帳本加錢幣」的前景圖，再輸出 Android 需要的所有檔案：
- mipmap-*/ic_launcher.png：舊版 Android 的圖示（48dp，圓角方形）
- mipmap-*/ic_launcher_foreground.png：自適應圖示的前景（108dp）
- mipmap-*/ic_launcher_monochrome.png：Android 13 主題圖示（單色剪影）
- mipmap-anydpi-v26/ic_launcher.xml、values/ic_launcher_background.xml
- tool/icon/app_icon_1024.png：1024×1024 的完整圖示（給文件、商店用）
- assets/app_icon.png：192×192，App 裡「關於上帳了」顯示的圖示
- ios/Runner/Assets.xcassets/AppIcon.appiconset/*.png：iPhone、iPad 的各種尺寸

需要 Pillow 和 Noto Sans CJK 字型（只用來畫錢幣上的 $）。
"""
import os

from PIL import Image, ImageDraw, ImageFont

S = 1024
TEAL = (0, 137, 123)        # App 主色 #00897B
TEAL_D = (0, 105, 92)
WHITE = (255, 255, 255)
PAGE_EDGE = (220, 240, 237)
AMBER = (255, 193, 7)
FONT = '/usr/share/fonts/opentype/noto/NotoSansCJK-Bold.ttc'

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
RES = os.path.join(ROOT, 'android', 'app', 'src', 'main', 'res')
IOS_ICONS = os.path.join(ROOT, 'ios', 'Runner', 'Assets.xcassets', 'AppIcon.appiconset')
DENSITIES = {'mdpi': 1, 'hdpi': 1.5, 'xhdpi': 2, 'xxhdpi': 3, 'xxxhdpi': 4}


def foreground():
    """前景：自適應圖示的畫布是 108dp，只有中間直徑 66dp 的圓保證看得到，
    所以圖案放在中間約 60% 的範圍裡。"""
    im = Image.new('RGBA', (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    x0, y0, x1, y1 = 330, 300, 694, 724
    d.rounded_rectangle([x0, y0, x1, y1], radius=40, fill=WHITE)   # 帳本
    d.rectangle([x0, y0, x0 + 56, y1], fill=PAGE_EDGE)               # 書背
    for i, y in enumerate([400, 470, 540, 610]):                     # 帳本的橫線
        d.rounded_rectangle([x0 + 100, y, x1 - 50 - (90 if i == 3 else 0), y + 20],
                            radius=10, fill=TEAL)
    cx, cy, r = 660, 650, 95                                         # 錢幣
    d.ellipse([cx - r, cy - r, cx + r, cy + r], fill=AMBER, outline=TEAL_D, width=14)
    d.text((cx, cy - 6), '$', font=ImageFont.truetype(FONT, 120, index=2),
           fill=TEAL_D, anchor='mm')
    return im


def main():
    fg = foreground()
    full = Image.new('RGBA', (S, S), TEAL + (255,))
    full.alpha_composite(fg)
    full.save(os.path.join(ROOT, 'tool', 'icon', 'app_icon_1024.png'))

    # 舊版圖示：取自適應圖示看得到的中間 72/108，裁成圓角方形。
    k = S * 18 // 108
    visible = full.crop((k, k, S - k, S - k)).resize((S, S), Image.LANCZOS)
    mask = Image.new('L', (S, S), 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, S - 1, S - 1], radius=220, fill=255)
    legacy = Image.new('RGBA', (S, S), (0, 0, 0, 0))
    legacy.paste(visible, (0, 0), mask)

    # 主題圖示：只要形狀（透明度），顏色由系統決定。
    mono = Image.new('RGBA', (S, S), (255, 255, 255, 0))
    mono.putalpha(fg.split()[3])

    os.makedirs(os.path.join(ROOT, 'assets'), exist_ok=True)
    legacy.resize((192, 192), Image.LANCZOS).save(os.path.join(ROOT, 'assets', 'app_icon.png'))

    for name, scale in DENSITIES.items():
        folder = os.path.join(RES, f'mipmap-{name}')
        os.makedirs(folder, exist_ok=True)
        legacy.resize((round(48 * scale),) * 2, Image.LANCZOS).save(
            os.path.join(folder, 'ic_launcher.png'))
        fg.resize((round(108 * scale),) * 2, Image.LANCZOS).save(
            os.path.join(folder, 'ic_launcher_foreground.png'))
        mono.resize((round(108 * scale),) * 2, Image.LANCZOS).save(
            os.path.join(folder, 'ic_launcher_monochrome.png'))

    folder = os.path.join(RES, 'mipmap-anydpi-v26')
    os.makedirs(folder, exist_ok=True)
    with open(os.path.join(folder, 'ic_launcher.xml'), 'w', encoding='utf-8') as f:
        f.write('''<?xml version="1.0" encoding="utf-8"?>
<!-- 自適應圖示（Android 8 以上）：背景色加前景圖，手機會依自己的樣式裁成圓形、方形或水滴形。
     monochrome：Android 13 的「主題圖示」，跟著桌布顏色變色。
     由 tool/icon/make_icons.py 產生。 -->
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@color/ic_launcher_background"/>
    <foreground android:drawable="@mipmap/ic_launcher_foreground"/>
    <monochrome android:drawable="@mipmap/ic_launcher_monochrome"/>
</adaptive-icon>
''')
    with open(os.path.join(RES, 'values', 'ic_launcher_background.xml'), 'w',
              encoding='utf-8') as f:
        f.write('''<?xml version="1.0" encoding="utf-8"?>
<resources>
    <!-- App 圖示的底色：和 App 主色相同的青綠色。由 tool/icon/make_icons.py 產生。 -->
    <color name="ic_launcher_background">#00897B</color>
</resources>
''')
    ios_icons(visible)
    print('圖示已產生')


def ios_icons(visible):
    """iOS 圖示：方形、不能有透明（App Store 會退件），圓角由系統自己裁。

    用和 Android 舊版圖示一樣的畫面（自適應圖示看得到的中間部分），
    檔名、尺寸照 Contents.json 列的清單輸出，這份清單是 flutter create 產生的。
    """
    import json
    with open(os.path.join(IOS_ICONS, 'Contents.json'), encoding='utf-8') as f:
        images = json.load(f)['images']
    rgb = visible.convert('RGB')        # 拿掉透明通道
    for image in images:
        points = float(image['size'].split('x')[0])
        pixels = round(points * int(image['scale'].rstrip('x')))
        rgb.resize((pixels, pixels), Image.LANCZOS).save(
            os.path.join(IOS_ICONS, image['filename']))


if __name__ == '__main__':
    main()
