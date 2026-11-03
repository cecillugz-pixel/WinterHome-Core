local D={}
D.defaults={kills={{name='杀戮之王',enabled=true,bonus=0.1,color={r=0.9,g=0.73,b=0.36}},{name='杀戮统领',enabled=true,bonus=0.07,color={r=0.78,g=0.8,b=0.84}},{name='杀戮精英',enabled=true,bonus=0.05,color={r=0.76,g=0.49,b=0.3}}},survival={{name='不朽传奇',enabled=true,bonus=0.1,color={r=0.9,g=0.73,b=0.36}},{name='生存大师',enabled=true,bonus=0.07,color={r=0.78,g=0.8,b=0.84}},{name='生存专家',enabled=true,bonus=0.05,color={r=0.76,g=0.49,b=0.3}}},guild={{name='至高之盟',enabled=true,bonus=0.05,color={r=0.9,g=0.73,b=0.36}},{name='卓越之盟',enabled=true,bonus=0.04,color={r=0.78,g=0.8,b=0.84}},{name='荣耀之盟',enabled=true,bonus=0.03,color={r=0.76,g=0.49,b=0.3}}}}
function D.get(definitions,board,rank)
 local group=(definitions or D.defaults)[board]
 return group and group[rank]
end
return D
