#!/usr/bin/env python3
"""Writes the built-in sticker pack to assets/stickers/<category>/<name>.svg (128x128, own artwork, MIT).

Run from the project root: python3 tool/make_stickers.py
"""
import pathlib
import shutil

OUT = pathlib.Path("assets/stickers")
INK = "#3B2A1E"  # facial features
W = 'stroke="#fff" stroke-width="7" stroke-linejoin="round" paint-order="stroke"'  # sticker edge


def svg(body: str) -> str:
    return f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 128 128">{body}</svg>\n'


def face(features: str, fill: str = "#FFCC4D", shade: str = "#F4A93A") -> str:
    return svg(
        f'<circle cx="64" cy="64" r="56" fill="{fill}" {W}/>'
        f'<path d="M20 74a46 46 0 0 0 88 0a50 50 0 0 1-88 0z" fill="{shade}" opacity=".45"/>' + features
    )


EYES = f'<ellipse cx="46" cy="52" rx="6" ry="9" fill="{INK}"/><ellipse cx="82" cy="52" rx="6" ry="9" fill="{INK}"/>'
SMILE = f'<path d="M40 76q24 22 48 0" fill="none" stroke="{INK}" stroke-width="6" stroke-linecap="round"/>'
CLOSED = (
    f'<path d="M37 54q9-10 18 0M73 54q9-10 18 0" fill="none" stroke="{INK}" stroke-width="6" stroke-linecap="round"/>'
)
OPEN_MOUTH = (
    f'<path d="M36 70h56q-4 30-28 30t-28-30z" fill="{INK}"/>'
    '<path d="M46 92q18-12 36 0q-8 8-18 8t-18-8z" fill="#FF6B81"/>'
)
HEART = "M64 112C30 88 12 70 12 46a25 25 0 0 1 52-10a25 25 0 0 1 52 10c0 24-18 42-52 66z"


def heart_at(x, y, s, color="#FF4D6D"):
    return f'<path d="{HEART}" fill="{color}" transform="translate({x} {y}) scale({s}) translate(-64 -64)"/>'


def star_points(cx, cy, r1, r2, n=5, rot=-90):
    import math

    pts = []
    for i in range(n * 2):
        r = r1 if i % 2 == 0 else r2
        a = math.radians(rot + i * 180 / n)
        pts.append(f"{cx + r * math.cos(a):.1f},{cy + r * math.sin(a):.1f}")
    return " ".join(pts)


CARAS = {
    "sonrisa": face(EYES + SMILE),
    "risa": face(CLOSED + OPEN_MOUTH),
    "guino": face(
        f'<ellipse cx="46" cy="52" rx="6" ry="9" fill="{INK}"/>'
        f'<path d="M73 54q9-8 18 0" fill="none" stroke="{INK}" stroke-width="6" stroke-linecap="round"/>' + SMILE
        + '<path d="M70 84q10 14 14 0z" fill="#FF6B81"/>'
    ),
    "enamorado": face(heart_at(45, 52, 0.26) + heart_at(83, 52, 0.26) + SMILE),
    "lentes": face(
        f'<path d="M24 44h80v6l-4 2q-2 18-18 18t-16-18h-4q0 18-16 18t-18-18l-4-2z" fill="#1E1E24"/>'
        '<path d="M32 52l10-6M72 52l10-6" stroke="#fff" stroke-width="4" stroke-linecap="round" opacity=".6"/>'
        f'<path d="M46 84q20 10 38-6" fill="none" stroke="{INK}" stroke-width="6" stroke-linecap="round"/>'
    ),
    "sorpresa": face(
        f'<circle cx="46" cy="50" r="8" fill="{INK}"/><circle cx="82" cy="50" r="8" fill="{INK}"/>'
        f'<path d="M36 34q8-6 16-2M76 32q8-4 16 2" fill="none" stroke="{INK}" stroke-width="5" stroke-linecap="round"/>'
        f'<ellipse cx="64" cy="86" rx="10" ry="13" fill="{INK}"/>'
    ),
    "triste": face(
        EYES
        + f'<path d="M42 90q22-18 44 0" fill="none" stroke="{INK}" stroke-width="6" stroke-linecap="round"/>'
        + '<path d="M86 62q6 12 0 18q-6-6 0-18z" fill="#4FC3F7"/>'
    ),
    "enojado": face(
        f'<path d="M34 40l22 10M94 40l-22 10" stroke="{INK}" stroke-width="6" stroke-linecap="round"/>'
        f'<circle cx="46" cy="58" r="6" fill="{INK}"/><circle cx="82" cy="58" r="6" fill="{INK}"/>'
        f'<path d="M44 92q20-14 40 0" fill="none" stroke="{INK}" stroke-width="6" stroke-linecap="round"/>',
        fill="#FF7A59",
        shade="#E5533A",
    ),
    "beso": face(
        f'<ellipse cx="46" cy="52" rx="6" ry="9" fill="{INK}"/>'
        f'<path d="M73 54q9-8 18 0" fill="none" stroke="{INK}" stroke-width="6" stroke-linecap="round"/>'
        f'<path d="M58 74q12 2 4 10q10 4-2 12" fill="none" stroke="{INK}" stroke-width="6" stroke-linecap="round"/>'
        + heart_at(96, 86, 0.22)
    ),
    "llorar_de_risa": face(
        CLOSED + OPEN_MOUTH + '<path d="M28 58q-14 10-8 24q12-2 14-16z" fill="#4FC3F7"/>'
        '<path d="M100 58q14 10 8 24q-12-2-14-16z" fill="#4FC3F7"/>'
    ),
    "meh": face(
        f'<ellipse cx="52" cy="54" rx="5" ry="8" fill="{INK}"/><ellipse cx="86" cy="54" rx="5" ry="8" fill="{INK}"/>'
        f'<path d="M48 86h34" stroke="{INK}" stroke-width="6" stroke-linecap="round"/>'
    ),
    "estrellado": face(
        f'<polygon points="{star_points(45, 52, 14, 6)}" fill="#FF8A00"/>'
        f'<polygon points="{star_points(83, 52, 14, 6)}" fill="#FF8A00"/>' + OPEN_MOUTH
    ),
    "dormido": face(
        CLOSED.replace("q9-10 18 0", "q9 8 18 0")
        + f'<ellipse cx="64" cy="88" rx="7" ry="5" fill="{INK}"/>'
        '<path d="M88 14h14l-14 14h14M106 2h9l-9 9h9" fill="none" stroke="#5C6BC0" stroke-width="4" '
        'stroke-linecap="round" stroke-linejoin="round"/>'
    ),
    "fiesta": face(
        EYES + OPEN_MOUTH + f'<path d="M78 14l26-10l-4 30z" fill="#7C4DFF" {W}/>'
        '<circle cx="104" cy="4" r="4" fill="#FFD60A"/>'
        '<rect x="14" y="20" width="6" height="10" rx="2" fill="#2EC4B6" transform="rotate(-30 17 25)"/>'
        '<rect x="24" y="104" width="6" height="10" rx="2" fill="#FF4D6D" transform="rotate(40 27 109)"/>'
        '<circle cx="110" cy="100" r="4" fill="#FFD60A"/>',
    ),
}

DIVERTIDOS = {
    "corazon": svg(f'<path d="{HEART}" fill="#FF4D6D" {W}/>'
                   '<path d="M30 40q4-14 18-14" fill="none" stroke="#fff" stroke-width="6" stroke-linecap="round" opacity=".7"/>'),
    "estrella": svg(f'<polygon points="{star_points(64, 68, 58, 26)}" fill="#FFD60A" {W}/>'
                    f'<polygon points="{star_points(64, 68, 30, 14)}" fill="#FFE97A"/>'),
    "fuego": svg(
        f'<path d="M64 6q8 22 26 38q20 20 16 46q-6 32-42 34q-36-2-42-34q-4-22 12-38q2 14 12 18q-6-36 18-64z" fill="#FF6B1A" {W}/>'
        '<path d="M64 52q4 14 14 24q10 12 6 26q-6 16-20 16q-16 0-20-16q-4-14 8-24q0 10 8 12q-4-22 4-38z" fill="#FFD60A"/>'
    ),
    "arcoiris": svg(
        # White band behind the arcs (radius 11..59) is the sticker edge.
        '<path d="M29 92a35 35 0 0 1 70 0" fill="none" stroke="#fff" stroke-width="48"/>'
        '<path d="M14 92a50 50 0 0 1 100 0" fill="none" stroke="#FF4D6D" stroke-width="10"/>'
        '<path d="M24 92a40 40 0 0 1 80 0" fill="none" stroke="#FFB020" stroke-width="10"/>'
        '<path d="M34 92a30 30 0 0 1 60 0" fill="none" stroke="#2EC4B6" stroke-width="10"/>'
        '<path d="M44 92a20 20 0 0 1 40 0" fill="none" stroke="#5C6BC0" stroke-width="10"/>'
        f'<path d="M4 104a14 14 0 0 1 16-18a16 16 0 0 1 28 4a10 10 0 0 1 0 20h-34a10 10 0 0 1-10-6z" fill="#fff" {W}/>'
        f'<path d="M78 104a14 14 0 0 1 16-18a16 16 0 0 1 28 4a10 10 0 0 1 0 20h-34a10 10 0 0 1-10-6z" fill="#fff" {W}/>'
    ),
    "rayo": svg(f'<path d="M74 4l-50 70h34l-10 50l52-74h-34z" fill="#FFD60A" {W}/>'),
    "pizza": svg(
        f'<path d="M14 26q50-22 100 0l-50 96z" fill="#FFC857" {W}/>'
        '<path d="M14 26q50-22 100 0l-6 12q-44-18-88 0z" fill="#C97B2B"/>'
        '<circle cx="46" cy="50" r="9" fill="#E63946"/><circle cx="80" cy="54" r="9" fill="#E63946"/>'
        '<circle cx="62" cy="82" r="8" fill="#E63946"/><circle cx="66" cy="44" r="3" fill="#2B9348"/>'
        '<circle cx="52" cy="70" r="3" fill="#2B9348"/>'
    ),
    "gato": svg(
        f'<path d="M18 30l8-24l24 22h28l24-22l8 24q8 14 8 34c0 32-24 56-54 56s-54-24-54-56q0-20 8-34z" fill="#9E9E9E" {W}/>'
        '<path d="M26 14l14 14l-16 6zM102 14l-14 14l16 6z" fill="#FF9AA2"/>'
        f'<ellipse cx="46" cy="64" rx="7" ry="10" fill="{INK}"/><ellipse cx="82" cy="64" rx="7" ry="10" fill="{INK}"/>'
        '<path d="M58 80h12l-6 7z" fill="#FF6B81"/>'
        f'<path d="M64 87q-6 8-14 4M64 87q6 8 14 4M24 78h18M24 88l18-4M104 78h-18M104 88l-18-4" fill="none" '
        f'stroke="{INK}" stroke-width="3.5" stroke-linecap="round"/>'
    ),
    "fantasma": svg(
        f'<path d="M20 60a44 44 0 0 1 88 0v58l-14-10l-15 12l-15-12l-15 12l-15-12l-14 10z" fill="#F5F5F7" '
        'stroke="#B0B0BC" stroke-width="3"/>'
        f'<ellipse cx="50" cy="58" rx="7" ry="11" fill="{INK}"/><ellipse cx="78" cy="58" rx="7" ry="11" fill="{INK}"/>'
        f'<ellipse cx="64" cy="84" rx="8" ry="10" fill="{INK}"/>'
    ),
    "corona": svg(
        f'<path d="M12 40l26 22l26-44l26 44l26-22l-10 64h-84z" fill="#FFC300" {W}/>'
        '<rect x="22" y="96" width="84" height="12" rx="3" fill="#E0A800"/>'
        '<circle cx="64" cy="70" r="8" fill="#E63946"/><circle cx="38" cy="78" r="6" fill="#2EC4B6"/>'
        '<circle cx="90" cy="78" r="6" fill="#2EC4B6"/>'
    ),
    "cohete": svg(
        '<g transform="rotate(35 64 64)">'
        f'<path d="M64 4q26 22 24 70h-48q-2-48 24-70z" fill="#ECEFF1" {W}/>'
        '<path d="M40 64l-16 24h18zM88 64l16 24h-18z" fill="#E63946"/>'
        '<circle cx="64" cy="44" r="10" fill="#4FC3F7" stroke="#5C6BC0" stroke-width="4"/>'
        '<path d="M50 74h28q0 22-14 40q-14-18-14-40z" fill="#FF8A00"/>'
        '<path d="M57 74h14q0 12-7 24q-7-12-7-24z" fill="#FFD60A"/></g>'
    ),
    "sol": svg(
        '<g stroke="#FFB020" stroke-width="9" stroke-linecap="round">'
        + "".join(
            f'<path d="M64 6v14" transform="rotate({a} 64 64)"/>' for a in range(0, 360, 45)
        )
        + "</g>"
        f'<circle cx="64" cy="64" r="36" fill="#FFD60A" {W}/>'
        '<path d="M36 56h56v4l-3 1q-1 12-12 12t-11-12h-4q0 12-11 12t-12-12l-3-1z" fill="#1E1E24"/>'
        f'<path d="M50 80q14 10 28 0" fill="none" stroke="{INK}" stroke-width="5" stroke-linecap="round"/>'
    ),
    "cactus": svg(
        f'<path d="M50 112v-80a14 14 0 0 1 28 0v32h8v-18a10 10 0 0 1 20 0v22a14 14 0 0 1-14 14h-14v30z'
        f'M50 74h-14a14 14 0 0 1-14-14v-14a10 10 0 0 1 20 0v10h8z" fill="#43AA8B" {W}/>'
        '<path d="M36 104h56l-6 20h-44z" fill="#E07A5F"/>'
        '<circle cx="64" cy="22" r="6" fill="#FF6B81"/>'
    ),
}

UTILES = {
    "flecha": svg(f'<path d="M8 54h70v-30l42 40l-42 40v-30h-70z" fill="#FF3B30" {W}/>'),
    "flecha_curva": svg(
        '<path d="M18 104q0-62 66-66" fill="none" stroke="#fff" stroke-width="26" stroke-linecap="round"/>'
        '<path d="M18 104q0-62 66-66" fill="none" stroke="#FF3B30" stroke-width="14" stroke-linecap="round"/>'
        f'<path d="M78 14l36 24l-36 26z" fill="#FF3B30" {W}/>'
    ),
    "circulo": svg(
        '<ellipse cx="64" cy="64" rx="54" ry="50" fill="none" stroke="#fff" stroke-width="16"/>'
        '<ellipse cx="64" cy="64" rx="54" ry="50" fill="none" stroke="#FF3B30" stroke-width="8"/>'
    ),
    "check": svg(
        f'<circle cx="64" cy="64" r="56" fill="#34C759" {W}/>'
        '<path d="M36 66l18 18l38-40" fill="none" stroke="#fff" stroke-width="13" stroke-linecap="round" stroke-linejoin="round"/>'
    ),
    "cruz": svg(
        f'<circle cx="64" cy="64" r="56" fill="#FF3B30" {W}/>'
        '<path d="M42 42l44 44M86 42l-44 44" stroke="#fff" stroke-width="13" stroke-linecap="round"/>'
    ),
    "alerta": svg(
        f'<path d="M64 10l58 102h-116z" fill="#FFCC00" {W}/>'
        '<path d="M64 44v34" stroke="#1E1E24" stroke-width="11" stroke-linecap="round"/>'
        '<circle cx="64" cy="94" r="7" fill="#1E1E24"/>'
    ),
    "pregunta": svg(
        f'<circle cx="64" cy="64" r="56" fill="#2F80ED" {W}/>'
        '<path d="M46 50a18 18 0 1 1 26 16q-8 4-8 14" fill="none" stroke="#fff" stroke-width="11" stroke-linecap="round"/>'
        '<circle cx="64" cy="98" r="7" fill="#fff"/>'
    ),
    "ubicacion": svg(
        f'<path d="M64 122q-44-46-44-74a44 44 0 0 1 88 0q0 28-44 74z" fill="#FF3B30" {W}/>'
        '<circle cx="64" cy="48" r="17" fill="#fff"/>'
    ),
    "dialogo": svg(
        f'<path d="M20 12h88a14 14 0 0 1 14 14v52a14 14 0 0 1-14 14h-52l-28 24v-24h-8a14 14 0 0 1-14-14v-52a14 14 0 0 1 14-14z" '
        'fill="#fff" stroke="#1E1E24" stroke-width="5" stroke-linejoin="round"/>'
    ),
    "pensamiento": svg(
        '<path d="M30 76a20 20 0 0 1-4-38a24 24 0 0 1 40-18a22 22 0 0 1 38 10a20 20 0 0 1 6 38a20 20 0 0 1-28 16'
        'a24 24 0 0 1-36-2a20 20 0 0 1-16-6z" fill="#fff" stroke="#1E1E24" stroke-width="5" stroke-linejoin="round"/>'
        '<circle cx="26" cy="102" r="9" fill="#fff" stroke="#1E1E24" stroke-width="4"/>'
        '<circle cx="12" cy="120" r="5" fill="#fff" stroke="#1E1E24" stroke-width="3.5"/>'
    ),
    "lupa": svg(
        '<path d="M78 78l38 38" stroke="#fff" stroke-width="26" stroke-linecap="round"/>'
        '<path d="M78 78l36 36" stroke="#5D4037" stroke-width="14" stroke-linecap="round"/>'
        '<circle cx="52" cy="52" r="40" fill="#BDE8FF" stroke="#fff" stroke-width="20"/>'
        '<circle cx="52" cy="52" r="40" fill="none" stroke="#455A64" stroke-width="10"/>'
        '<path d="M32 44q4-14 18-16" fill="none" stroke="#fff" stroke-width="6" stroke-linecap="round"/>'
    ),
    "estallido": svg(f'<polygon points="{star_points(64, 64, 60, 42, n=12)}" fill="#FFD60A" {W}/>'
                     f'<polygon points="{star_points(64, 64, 48, 34, n=12)}" fill="#FF8A00"/>'),
    "etiqueta": svg(
        f'<path d="M66 8h44a10 10 0 0 1 10 10v44l-56 56a10 10 0 0 1-14 0l-40-40a10 10 0 0 1 0-14z" fill="#2EC4B6" {W}/>'
        '<circle cx="96" cy="32" r="9" fill="#fff"/>'
    ),
    "pulgar": svg(
        f'<path d="M14 58h22v58h-22z" fill="#2F80ED" {W}/>'
        f'<path d="M40 60l22-44q14-2 14 14l-6 24h38a10 10 0 0 1 10 12l-8 40a12 12 0 0 1-12 10h-58z" fill="#FFCC4D" {W}/>'
        '<path d="M80 70h26M78 86h24M76 102h20" stroke="#F4A93A" stroke-width="4" stroke-linecap="round"/>'
    ),
}


def main():
    if OUT.exists():
        shutil.rmtree(OUT)
    for cat, items in (("caras", CARAS), ("divertidos", DIVERTIDOS), ("utiles", UTILES)):
        d = OUT / cat
        d.mkdir(parents=True)
        for name, text in items.items():
            (d / f"{name}.svg").write_text(text)
    # The brand axolotl joins the fun pack.
    # The brand axolotl joins the fun pack, cropped to its drawing.
    mark = pathlib.Path("assets/brand/axolotl.svg").read_text().replace('viewBox="0 0 1024 1024"', 'viewBox="70 250 884 540"')
    (OUT / "divertidos" / "ajolote.svg").write_text(mark)


if __name__ == "__main__":
    main()
