"""產生 Google Play 商店頁面用的圖片（階段 15）。

- docs/上架準備/商店圖片/icon-512.png：商店圖示，512×512，不透明
- docs/上架準備/商店圖片/feature-graphic-1024x500.png：宣傳圖（商店頁面最上方的橫幅）

需要先有 tool/icon/app_icon_1024.png（make_icons.py 產生）和
docs/images/screens/ 的畫面截圖（用編造的資料畫的）。

執行：python3 -I tool/store/make_store_graphics.py
"""
import os

from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
OUT = os.path.join(ROOT, 'docs', '上架準備', '商店圖片')
FONT = '/usr/share/fonts/opentype/noto/NotoSansCJK-Bold.ttc'
FONT_REGULAR = '/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc'
TC = 3  # 字型檔裡第 3 套是繁體中文（Noto Sans CJK TC）
TEAL = (0, 137, 123)


def rounded(img, radius):
    mask = Image.new('L', img.size, 0)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, *img.size), radius, fill=255)
    out = img.convert('RGBA')
    out.putalpha(mask)
    return out


def main():
    os.makedirs(OUT, exist_ok=True)
    icon = Image.open(os.path.join(ROOT, 'tool', 'icon', 'app_icon_1024.png')).convert('RGBA')

    # 商店圖示：Play 要求 512×512、32 位元 PNG。商店會自己加圓角，所以給方形。
    square = Image.new('RGBA', icon.size, TEAL + (255,))
    square.alpha_composite(icon)
    square.convert('RGB').resize((512, 512), Image.LANCZOS).save(os.path.join(OUT, 'icon-512.png'))

    # 宣傳圖 1024×500：左邊圖示和文字，右邊兩張手機畫面。
    w, h = 1024, 500
    g = Image.new('RGBA', (w, h), TEAL + (255,))
    d = ImageDraw.Draw(g)
    # 右下角淡淡的大圓，畫面不會太單調
    d.ellipse((620, 120, 1220, 720), fill=(0, 121, 107, 255))

    # 圖示的底色和背景相同：加陰影和細白框才看得出是一個圖示
    shadow = Image.new('RGBA', (w, h), (0, 0, 0, 0))
    ImageDraw.Draw(shadow).rounded_rectangle((66, 98, 186, 218), 28, fill=(0, 0, 0, 110))
    g.alpha_composite(shadow.filter(ImageFilter.GaussianBlur(8)))
    g.alpha_composite(rounded(icon.resize((120, 120), Image.LANCZOS), 28), (64, 92))
    d.rounded_rectangle((64, 92, 184, 212), 28, outline=(178, 223, 219), width=2)
    title = ImageFont.truetype(FONT, 72, index=TC)
    body = ImageFont.truetype(FONT_REGULAR, 30, index=TC)
    d.text((64, 230), '上帳了', font=title, fill='white')
    d.text((64, 330), '看懂錢花到哪裡', font=body, fill='white')
    d.text((64, 378), '資料只存在你的手機', font=body, fill=(224, 242, 241))

    screens = os.path.join(ROOT, 'docs', 'images', 'screens')
    for name, x, y in [('05-趨勢.png', 560, 60), ('04-統計本月.png', 780, 110)]:
        shot = Image.open(os.path.join(screens, name)).convert('RGB').resize((216, 384), Image.LANCZOS)
        phone = rounded(shot, 22)
        shadow = Image.new('RGBA', (w, h), (0, 0, 0, 0))
        ImageDraw.Draw(shadow).rounded_rectangle((x + 6, y + 10, x + 222, y + 394), 22, fill=(0, 0, 0, 90))
        g.alpha_composite(shadow.filter(ImageFilter.GaussianBlur(10)))
        g.alpha_composite(phone, (x, y))
    # 宣傳圖不能有透明
    g.convert('RGB').save(os.path.join(OUT, 'feature-graphic-1024x500.png'))
    print('商店圖片已產生')


if __name__ == '__main__':
    main()
