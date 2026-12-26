# Shared geometry for the Orbit body figure (units: 200 x 472, figure faces left).
#
# The outline and the arm are lists of anchor points. A closed Catmull-Rom spline runs
# through them and is turned into cubic curves, so every edge is smooth. Edit the anchors,
# then run gen_swift.py (app) and render.py (previews).
UNIT_W, UNIT_H = 200.0, 472.0
FIG_X0, FIG_X1 = 55.0, 145.0  # horizontal extent of the figure, for centering

def M(x,y): return ("M",(x,y))
def C(a,b,c,d,e,f): return ("C",(a,b,c,d,e,f))
def L(x,y): return ("L",(x,y))

def spline(pts, closed=True, tension=0.5):
    """Catmull-Rom through pts, as M/C commands (closed loop or open stroke)."""
    n = len(pts)
    def p(i):
        if closed: return pts[i % n]
        return pts[max(0, min(n - 1, i))]
    out = [M(*pts[0])]
    last = n if closed else n - 1
    k = tension / 3 * 2  # 0.5 tension gives the standard 1/6 handles
    for i in range(last):
        p0, p1, p2, p3 = p(i - 1), p(i), p(i + 1), p(i + 2)
        c1 = (p1[0] + (p2[0] - p0[0]) * k / 2, p1[1] + (p2[1] - p0[1]) * k / 2)
        c2 = (p2[0] - (p3[0] - p1[0]) * k / 2, p2[1] - (p3[1] - p1[1]) * k / 2)
        out.append(C(round(c1[0], 1), round(c1[1], 1), round(c2[0], 1), round(c2[1], 1), p2[0], p2[1]))
    return out

# Outline, starting at the crown and going down the front (face, chest, belly, legs),
# around the foot, then up the back.
BODY_ANCHORS = [
 (100,11), (86,15), (76,24), (72,36), (71,46), (66,52), (62,57), (66,61), (66,66), (67,72),
 (72,78), (76,84), (75,96), (72,107), (68,116), (65,130), (65,146),
 (67,164), (69,182), (69,200), (71,216), (76,232), (80,250), (81,272), (82,300), (84,326),
 (85,342), (86,366), (88,392), (90,412), (88,421), (80,425), (68,430), (61,434), (61,438),
 (66,440), (100,440), (117,440), (123,437), (124,430), (121,420), (118,404), (119,384),
 (122,364), (122,346), (119,330), (120,306), (124,284), (131,266), (137,250), (138,234),
 (134,218), (128,202), (127,186), (130,166), (134,146), (134,126), (130,112), (124,102),
 (121,94), (122,84), (127,76), (131,64), (132,48), (128,30), (117,16),
]
BODY = spline(BODY_ANCHORS)

# The arm hangs just in front of the side seam. Its top is the round of the shoulder,
# drawn without an edge so the arm grows out of the body. The hand has a thumb in front
# and fingers that curl a little toward the thigh.
ARM_ANCHORS = [
 (101,104), (93,110), (90,124), (89,148), (89,172), (86,198), (83,222), (82,240),
 (78,252), (76,264), (77,278), (80,289), (85,295), (90,293), (93,284), (95,270),
 (94,256), (93,246), (97,228), (102,206), (107,184), (111,164), (114,146), (115,128), (112,112),
]
ARM = spline(ARM_ANCHORS)
# The visible edge: from the front of the shoulder down the front of the arm, around the
# hand and up the back of the arm, stopping short of the shoulder so it blends in.
ARM_EDGE = spline(ARM_ANCHORS[2:], closed=False)
# A soft line for the thumb, so the hand reads as a hand.
THUMB = spline([(81,253), (82,263), (86,271)], closed=False)

POINTS = {
 "baihui": (100,16), "shangDantian": (81,42), "yuzhen": (125,68), "dazhui": (117,100),
 "zhongDantian": (77,148), "mingmen": (123,190), "xiaDantian": (78,214), "weilu": (131,236),
 "huiyin": (108,258), "laogong": (85,276), "yongquan": (84,434),
}
ORBIT = ["xiaDantian","huiyin","weilu","mingmen","dazhui","yuzhen","baihui","shangDantian","zhongDantian"]
# Where each label sits: "left" = text ends left of the dot, "right" = starts right of it,
# "aboveRight" for the crown, "belowRight" = starts right of the dot, a little lower,
# "farLeft" = ends left of the whole figure, level with the dot (the soles, past the toes).
LABEL_SIDE = {
 "baihui":"aboveRight","shangDantian":"left","yuzhen":"right","dazhui":"right","zhongDantian":"left",
 "mingmen":"right","xiaDantian":"left","weilu":"right","huiyin":"belowRight","laogong":"left","yongquan":"farLeft",
}
NAMES = {"xiaDantian":("Xia Dantian","Lower belly"),"huiyin":("Huiyin","Perineum"),"weilu":("Weilu","Tailbone"),
 "mingmen":("Mingmen","Lower back"),"dazhui":("Dazhui","Base of the neck"),"yuzhen":("Yuzhen","Back of the head"),
 "baihui":("Baihui","Crown"),"shangDantian":("Shang Dantian","Between the eyebrows"),
 "zhongDantian":("Zhong Dantian","Center of the chest"),"laogong":("Laogong","Center of the palms"),"yongquan":("Yongquan","Soles of the feet")}
