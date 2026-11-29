import cv2, numpy as np, sys
S=sys.argv[1]
img=cv2.imread(S+'/heist/interior_src.png')
# remove the golden payline across the reels (thin horizontal band) before cutting the symbols
line=np.zeros(img.shape[:2],np.uint8)
line[812:830,420:770]=255
clean=cv2.inpaint(img,line,5,cv2.INPAINT_TELEA)

cream=np.array([235,243,247],np.float32)  # BGR of the reel paper (sampled below)
for name,(x0,y0,x1,y1) in {"coin":(428,762,522,868),"sack":(538,752,646,876),"bar":(652,768,768,872)}.items():
    pad=14
    big=clean[y0-pad:y1+pad,x0-pad:x1+pad].copy()
    gm=np.zeros(big.shape[:2],np.uint8)
    bg=np.zeros((1,65),np.float64); fg=np.zeros((1,65),np.float64)
    cv2.grabCut(big,gm,(pad+2,pad+2,x1-x0-4,y1-y0-4),bg,fg,8,cv2.GC_INIT_WITH_RECT)
    m=np.where((gm==1)|(gm==3),255,0).astype(np.uint8)[pad:-pad,pad:-pad]
    m=cv2.morphologyEx(m,cv2.MORPH_OPEN,np.ones((3,3),np.uint8))
    paper=0
    # the payline glow leaks sideways at mid-height: clip that band to the symbol's own width
    band0,band1=max(0,800-y0),min(m.shape[0],846-y0)
    rows=np.r_[0:band0,band1:m.shape[0]]
    cols=np.where(m[rows].any(axis=0))[0]
    if len(cols):
        m[band0:band1,:cols.min()]=0
        m[band0:band1,cols.max()+1:]=0
    n,lab,stats,_=cv2.connectedComponentsWithStats(m)
    keep=1+np.argmax(stats[1:,cv2.CC_STAT_AREA])
    m=np.where(lab==keep,255,0).astype(np.uint8)
    # fill holes (inner light parts of the symbol)
    flood=m.copy(); h,w=m.shape
    ff=np.zeros((h+2,w+2),np.uint8)
    cv2.floodFill(flood,ff,(0,0),255)
    m=m|cv2.bitwise_not(flood)
    alpha=cv2.GaussianBlur(m,(0,0),0.8)
    rgba=np.dstack([clean[y0:y1,x0:x1],alpha])
    cv2.imwrite(S+'/heist/sym_%s.png'%name,rgba)
    print(name,paper,rgba.shape)
sheet=np.full((140,420,3),(60,40,70),np.uint8)
for i,name in enumerate(["coin","sack","bar"]):
    s=cv2.imread(S+'/heist/sym_%s.png'%name,cv2.IMREAD_UNCHANGED)
    a=s[...,3:4]/255.0; h,w=s.shape[:2]
    sheet[10:10+h,10+i*140:10+i*140+w]=(s[...,:3]*a+sheet[10:10+h,10+i*140:10+i*140+w]*(1-a)).astype(np.uint8)
cv2.imwrite(S+'/heist/sym_sheet.png',sheet)
