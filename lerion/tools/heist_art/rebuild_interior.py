import cv2, numpy as np, sys
S=sys.argv[1]
src8=cv2.imread(S+'/heist/interior_src.png')
img=src8.astype(np.float32)
H,W=img.shape[:2]
mask=np.zeros((H,W),np.uint8)
pufi=np.array([(85,745),(118,688),(165,712),(225,700),(262,672),(298,690),(312,760),(318,800),(335,845),(362,860),(360,905),(318,930),(300,975),(312,1040),(338,1095),(322,1128),(240,1128),(200,1110),(150,1128),(110,1120),(110,1070),(60,1050),(20,1010),(0,1000),(0,970),(5,950),(40,915),(120,875),(165,875),(150,850),(110,800)],np.int32)
cv2.fillPoly(mask,[pufi],255)
cv2.rectangle(mask,(0,815),(150,880),255,-1)
mask=cv2.dilate(mask,np.ones((25,25),np.uint8))
mask[:668,:]=0
# smooth lighting of the hidden region from its surroundings
light=cv2.inpaint(src8,mask,30,cv2.INPAINT_TELEA).astype(np.float32)
light=cv2.GaussianBlur(light,(0,0),18)
# no pink cast from the hidden wing: keep the brightness, use the wall's own warm grey
wall=img[600:668,188:276].reshape(-1,3).mean(0)
lum=light.mean(axis=2,keepdims=True)
light=0.35*light+0.65*lum*(wall/wall.mean())
detail=np.ones_like(img)
def detail_of(box):
    x0,y0,x1,y1=box
    t=img[y0:y1,x0:x1]
    return t/np.maximum(cv2.GaussianBlur(t,(0,0),12),1.0)
def tile(dst_box, src_box, shift=0.5, flip=True):
    x0,y0,x1,y1=dst_box
    d=detail_of(src_box); th,tw=d.shape[:2]
    row=0; y=y0
    while y<y1:
        x=x0-int(row*tw*shift)%tw
        col=0
        while x<x1:
            t=d[:, ::-1] if (flip and (row+col)%2) else d
            ax0,ay0=max(x,x0),y; ax1,ay1=min(x+tw,x1),min(y+th,y1)
            detail[ay0:ay1,ax0:ax1]=t[ay0-y:ay1-y,ax0-x:ax1-x]
            x+=tw; col+=1
        y+=th; row+=1
tile((55,668,292,1002),(188,600,276,668))
tile((290,672,348,1002),(290,672,346,712),0.0,False)
tile((0,700,57,1002),(0,790,55,850),0.0,False)
tile((0,1000,365,1135),(150,1135,290,1205))
rebuilt=np.clip(detail*light,0,255)
alpha=cv2.GaussianBlur(mask.astype(np.float32)/255.0,(0,0),6)[...,None]
res=img*(1-alpha)+rebuilt*alpha
res8=np.clip(res,0,255).astype(np.uint8)
lever_mask=np.zeros((H,W),np.uint8)
lever=np.array([(845,690),(870,680),(905,690),(910,735),(885,760),(872,885),(848,885),(855,760),(838,735)],np.int32)
cv2.fillPoly(lever_mask,[lever],255)
lever_mask=cv2.dilate(lever_mask,np.ones((9,9),np.uint8))
res8=cv2.inpaint(res8,lever_mask,7,cv2.INPAINT_NS)
cv2.imwrite(S+'/heist/interior_clean.png',res8)
cv2.imwrite(S+'/heist/clean_crop.png',res8[560:1250,0:941])
lm=np.zeros((H,W),np.uint8)
cv2.fillPoly(lm,[lever],255)
lm=cv2.GaussianBlur(lm,(0,0),1.2)
x0,y0,x1,y1=830,675,915,890
cv2.imwrite(S+'/heist/lever.png',np.dstack([src8[y0:y1,x0:x1],lm[y0:y1,x0:x1]]))
