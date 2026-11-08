local D={}
D.defaults={kills={{name=getText('IGUI_WH_title_kills1'),enabled=true,bonus=0.1,color={r=0.9,g=0.73,b=0.36}},{name=getText('IGUI_WH_title_kills2'),enabled=true,bonus=0.07,color={r=0.78,g=0.8,b=0.84}},{name=getText('IGUI_WH_title_kills3'),enabled=true,bonus=0.05,color={r=0.76,g=0.49,b=0.3}}},survival={{name=getText('IGUI_WH_title_survival1'),enabled=true,bonus=0.1,color={r=0.9,g=0.73,b=0.36}},{name=getText('IGUI_WH_title_survival2'),enabled=true,bonus=0.07,color={r=0.78,g=0.8,b=0.84}},{name=getText('IGUI_WH_title_survival3'),enabled=true,bonus=0.05,color={r=0.76,g=0.49,b=0.3}}},guild={{name=getText('IGUI_WH_title_guild1'),enabled=true,bonus=0.05,color={r=0.9,g=0.73,b=0.36}},{name=getText('IGUI_WH_title_guild2'),enabled=true,bonus=0.04,color={r=0.78,g=0.8,b=0.84}},{name=getText('IGUI_WH_title_guild3'),enabled=true,bonus=0.03,color={r=0.76,g=0.49,b=0.3}}}}
function D.get(definitions,board,rank)
 local group=(definitions or D.defaults)[board]
 return group and group[rank]
end
return D
