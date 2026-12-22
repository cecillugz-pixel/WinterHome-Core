package zombie.network;
import java.util.ArrayList;
import zombie.core.raknet.UdpConnection;
public class GameServer {
    private static final ArrayList<String> consoleCommands=new ArrayList<>();
    private static String handleServerCommand(String line,UdpConnection conn){return "original:"+line;}
    static String remote(String s){return handleServerCommand(s,null);}
    public static void main(String[] args){
        consoleCommands.add("save");
        consoleCommands.add("balance");
        consoleCommands.add("money \"小晨\" casino_chips 5");
        consoleCommands.add("car \"小晨\" Base.Invalid 0");
        for(int i=0;i<consoleCommands.size();i++){
            String s=consoleCommands.get(i);
            String result=handleServerCommand(s,null);
            System.out.println(result);
            if(i==0?!result.equals("original:save"):!result.startsWith("[Admin] balance"))throw new AssertionError();
        }
        if(!remote("balance").equals("original:balance"))throw new AssertionError();
        System.out.println("PASS passthrough + isolated main console");
    }
}
