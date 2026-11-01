-- The original rewards-card painter, shared by the inspection and service windows.
local Card={}
Card.TIER_COLOUR={bronze={.85,.55,.3},silver={.82,.84,.88},gold={1,.82,.3},platinum={.85,.93,1}}
function Card.draw(ui,x,y,w,h,state,fontS,fontM,fontL)
 local texture=getTexture("media/textures/KnoxGamble/RewardsCard.png")
 if texture then ui:drawTextureScaled(texture,x,y,w,h,1,1,1,1) end
 if not state then return end
 local color=Card.TIER_COLOUR[state.tier] or KnoxGamble.Client.GOLD
 local k=w/856;local stripY=y+380*k
 ui:drawText(state.tierLabel,x+60*k,stripY+8*k,color[1],color[2],color[3],1,fontL)
 ui:drawTextRight(KnoxGamble.T("IGUI_KnoxGamble_Rewards_Points",tostring(state.points or 0)),
  x+w-60*k,stripY+12*k,1,1,1,1,fontM)
 if state.owner then
  ui:drawText(state.owner,x+60*k,stripY+8*k+getTextManager():getFontHeight(fontL),.85,.85,.85,1,fontS)
 end
end
return Card
