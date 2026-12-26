# Shared geometry for the Orbit body figure (units: 200 x 460, figure faces left).
UNIT_W, UNIT_H = 200.0, 472.0
FIG_X0, FIG_X1 = 55.0, 145.0  # horizontal extent of the figure, for centering

def M(x,y): return ("M",(x,y))
def C(a,b,c,d,e,f): return ("C",(a,b,c,d,e,f))
def L(x,y): return ("L",(x,y))

BODY = [
 M(102,12), C(84,12,70,24,68,40), C(67,46,66,50,62,55), L(58,62), C(60,65,63,66,64,67),
 C(64,70,66,72,65,75), C(66,79,70,82,74,84), C(74,86,74,92,74,98), C(74,104,72,108,68,112),
 C(63,120,62,132,64,148), C(65,164,68,178,69,192), C(70,206,73,220,80,232),
 C(84,242,83,252,82,262), C(80,300,82,330,85,350), C(88,370,90,395,92,414),
 C(90,420,76,424,62,428), C(55,430,55,437,62,438), L(118,438), C(126,438,126,428,121,420),
 C(118,400,122,380,122,364), C(124,346,120,330,120,318), C(124,296,132,272,136,252),
 C(144,240,144,220,136,204), C(130,194,128,184,130,170), C(134,148,136,124,126,106),
 C(123,99,122,94,123,86), C(128,80,133,72,134,58), C(136,34,122,12,102,12),
]
ARM = [
 M(99,112), C(93,140,92,170,94,192), C(92,214,86,236,82,252), C(78,262,74,276,74,290),
 C(76,299,86,299,90,292), C(94,280,96,266,96,254), C(102,236,108,214,110,194),
 C(114,170,118,140,116,118), C(112,108,103,106,99,112),
]
POINTS = {
 "baihui": (102,17), "shangDantian": (80,42), "yuzhen": (127,66), "dazhui": (118,101),
 "zhongDantian": (76,148), "mingmen": (124,190), "xiaDantian": (78,214), "weilu": (131,236),
 "huiyin": (108,258), "laogong": (84,272), "yongquan": (84,433),
}
ORBIT = ["xiaDantian","huiyin","weilu","mingmen","dazhui","yuzhen","baihui","shangDantian","zhongDantian"]
# Where each label sits: "left" = text ends left of the dot, "right" = starts right of it,
# "belowRight" = starts right of the dot, a little lower; "aboveRight" for the crown.
LABEL_SIDE = {
 "baihui":"aboveRight","shangDantian":"left","yuzhen":"right","dazhui":"right","zhongDantian":"left",
 "mingmen":"right","xiaDantian":"left","weilu":"right","huiyin":"belowRight","laogong":"left","yongquan":"belowRight",
}
NAMES = {"xiaDantian":("Xia Dantian","Lower belly"),"huiyin":("Huiyin","Perineum"),"weilu":("Weilu","Tailbone"),
 "mingmen":("Mingmen","Lower back"),"dazhui":("Dazhui","Base of the neck"),"yuzhen":("Yuzhen","Back of the head"),
 "baihui":("Baihui","Crown"),"shangDantian":("Shang Dantian","Between the eyebrows"),
 "zhongDantian":("Zhong Dantian","Center of the chest"),"laogong":("Laogong","Center of the palms"),"yongquan":("Yongquan","Soles of the feet")}
