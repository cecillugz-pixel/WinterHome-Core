import java.nio.file.*;
import java.util.jar.*;
import java.util.Arrays;
class Smoke extends ClassLoader {
    JarFile jar;
    Smoke(String file)throws Exception{jar=new JarFile(file);}
    protected Class<?> findClass(String n)throws ClassNotFoundException{
        try{var e=jar.getJarEntry(n.replace('.','/')+".class");if(e==null)throw new ClassNotFoundException(n);
        byte[] b=jar.getInputStream(e).readAllBytes();
        return defineClass(n,b,0,b.length);}catch(java.io.IOException e){throw new ClassNotFoundException(n,e);}
    }
    Class<?> k(String n)throws Exception{return loadClass("se.krka.kahlua."+n);}
    public static void main(String[] args)throws Exception{new Smoke(args[0]).test(args);}
    void test(String[] args)throws Exception{
        var p=k("j2se.J2SEPlatform").getConstructor().newInstance();
        var t=k("vm.KahluaTable");var env=p.getClass().getMethod("newTable").invoke(p);
        k("stdlib.BaseLib").getMethod("register",t).invoke(null,env);
        for(String cls:new String[]{"j2se.MathLib","stdlib.StringLib","stdlib.TableLib"})k(cls).getMethod("register",k("vm.Platform"),t).invoke(null,p,env);
        var thread=k("vm.KahluaThread").getConstructor(k("vm.Platform"),t).newInstance(p,env);
        thread.getClass().getField("debugOwnerThread").set(thread,Thread.currentThread());
        var cm=k("converter.KahluaConverterManager");
        var caller=k("integration.LuaCaller").getConstructor(cm).newInstance(cm.getConstructor().newInstance());
        var compile=k("luaj.compiler.LuaCompiler").getMethod("loadstring",String.class,String.class,t);
        var call=caller.getClass().getMethod("pcall",thread.getClass(),Object.class,Object[].class);
        var setup=compile.invoke(null,Files.readString(Path.of("tests/mock.lua")),"mock",env);
        System.out.println(Arrays.toString((Object[])call.invoke(caller,thread,setup,new Object[]{"马走日"})));
        if(args.length>1){
            String code="local function module()\n"+Files.readString(Path.of(args[1]))+"\nend\nlocal g=module()\nfunction require(x) return g end\nreturn 'installed'";
            Object[] r=(Object[])call.invoke(caller,thread,compile.invoke(null,code,"reward",env),new Object[]{});
            if(!"installed".equals(r[1]))throw new AssertionError(Arrays.toString(r));
        }
        for(String line:Files.readAllLines(Path.of("tests/cases.txt"))){
            var a=line.split(" ",5);
            var chunk=compile.invoke(null,Files.readString(Path.of("admin.lua")),"WinterHomeAdmin",env);
            Object[] r=(Object[])call.invoke(caller,thread,chunk,new Object[]{a[0],a[1],a[2],a[3]});
            System.out.println(line+" => "+Arrays.toString(r));
            if(!Boolean.TRUE.equals(r[0])||r.length<2||!r[1].toString().startsWith(a[4]))throw new AssertionError(line);
        }
        if(args.length>1){
            Object[] r=(Object[])call.invoke(caller,thread,compile.invoke(null,"return checkTickets()","verify",env),new Object[]{});
            if(!Double.valueOf(1).equals(r[1]))throw new AssertionError(Arrays.toString(r));
            System.out.println("PASS Core grantItem: one matching LP400 ticket synced");
        }
    }
}
