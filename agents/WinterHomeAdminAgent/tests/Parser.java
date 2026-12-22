package winterhome.admin;
public class Parser {
 public static void main(String[] args){
    String[] yes={"balance 马走日","money \"马走日\" 冬日币 +10","money\t\"马走日\"\t冬日币\t+10","money \"小 晨\" 喵喵币 -20","car 马走日 Base.78lamboCountachLP400","car test Base.Car 10","money A mew_coins 1","money A coins -2147483647"};
    String[] no={"balance","balance a b","money a coins 0","money a coins -2147483648","money a casino_chips 5","money a guild_contrib 1","money a research_data 3","money a recipe_pages 1","money a coins 1.0","money a coins 1e2","money a coins 1 extra","car a Car","car a Base.X 11","car a Base.X -1","money \"x coins 3","car a Base.X;quit","whbalance a"};
    for(String s:yes)if(Console.parse(s)==null)throw new AssertionError(s);
    for(String s:no)if(Console.parse(s)!=null)throw new AssertionError(s);
    System.out.println("PASS parser "+(yes.length+no.length));
 }
}
