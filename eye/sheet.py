import sys, os
from PIL import Image
d=sys.argv[1]; fs=['iris_eye','iris_eye_vr','iris_eye_34','iris_eye_night','iris_eye_vr_night','iris_eye_vr_34']
sheet=Image.new('RGB',(900,600))
for i,f in enumerate(fs):
    p=os.path.join(d,'small',f+'.jpg')
    if os.path.exists(p): sheet.paste(Image.open(p).resize((300,300)),((i%3)*300,(i//3)*300))
sheet.save(os.path.join(d,'sheet.jpg'),quality=80); print(os.path.getsize(os.path.join(d,'sheet.jpg')))
