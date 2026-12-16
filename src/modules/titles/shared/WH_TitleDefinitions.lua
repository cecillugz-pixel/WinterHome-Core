local D={}
D.defaults={kills={{name=getText('IGUI_WH_title_kills1'),enabled=true,bonus=0.1,color={r=0.9,g=0.73,b=0.36}},{name=getText('IGUI_WH_title_kills2'),enabled=true,bonus=0.07,color={r=0.78,g=0.8,b=0.84}},{name=getText('IGUI_WH_title_kills3'),enabled=true,bonus=0.05,color={r=0.76,g=0.49,b=0.3}}},survival={{name=getText('IGUI_WH_title_survival1'),enabled=true,bonus=0.1,color={r=0.9,g=0.73,b=0.36}},{name=getText('IGUI_WH_title_survival2'),enabled=true,bonus=0.07,color={r=0.78,g=0.8,b=0.84}},{name=getText('IGUI_WH_title_survival3'),enabled=true,bonus=0.05,color={r=0.76,g=0.49,b=0.3}}},guild={{name=getText('IGUI_WH_title_guild1'),enabled=true,bonus=0.05,color={r=0.9,g=0.73,b=0.36}},{name=getText('IGUI_WH_title_guild2'),enabled=true,bonus=0.04,color={r=0.78,g=0.8,b=0.84}},{name=getText('IGUI_WH_title_guild3'),enabled=true,bonus=0.03,color={r=0.76,g=0.49,b=0.3}}}}
-- Permanent administrator-granted titles: no extra admin menu or gameplay bonuses.
D.special={
 {name=getText('IGUI_WH_title_special1'),enabled=true,bonus=0,color={r=0.93,g=0.40,b=0.81}},
 {name=getText('IGUI_WH_title_special2'),enabled=true,bonus=0,color={r=0.64,g=0.64,b=0.64}},
 {name=getText('IGUI_WH_title_special3'),enabled=true,bonus=0,color={r=0.89,g=0.64,b=0.28}},
 {name=getText('IGUI_WH_title_special4'),enabled=true,bonus=0,color={r=0.89,g=0.32,b=0.32}},
 {name=getText('IGUI_WH_title_special5'),enabled=true,bonus=0,color={r=0.45,g=0.77,b=0.67}},
 {name=getText('IGUI_WH_title_special6'),enabled=true,bonus=0,color={r=0.67,g=0.55,b=0.91}},
 {name=getText('IGUI_WH_title_special7'),enabled=true,bonus=0,color={r=0.96,g=0.78,b=0.28}},
}
function D.get(definitions,board,rank)
 local group=board=='special' and ((definitions and definitions.special) or D.special) or (definitions or D.defaults)[board]
 return group and group[rank]
end
return D
