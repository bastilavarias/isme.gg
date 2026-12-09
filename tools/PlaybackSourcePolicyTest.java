package gg.isme.tv;

import java.io.IOException;
import java.util.List;
import java.util.ArrayList;

public final class PlaybackSourcePolicyTest {
    private static void require(boolean value,String message) {
        if(!value)throw new AssertionError(message);
    }
    public static void main(String[] args) throws Exception {
        List<SourceProviders.Provider> visited=new ArrayList<>();
        List<Integer> result=SourceProviders.firstViable(provider->{
            visited.add(provider);
            return provider==SourceProviders.Provider.TORRENTIO?List.of(0):List.of(5);
        }, n->n>0,SourceProviders.deadlineAfter(1000));
        require(result.equals(List.of(5))&&visited.size()==2,"weak primary should not block viable fallback");
        result=SourceProviders.firstViable(provider->{
            if(provider==SourceProviders.Provider.TORRENTIO)return List.of(0);
            throw new IOException("unavailable");
        },n->n>0,SourceProviders.deadlineAfter(1000));
        require(result.equals(List.of(0)),"unknown availability is retained when no better result exists");
        visited.clear();
        result=SourceProviders.firstViable(provider->{visited.add(provider);return List.of(1);},
            n->n>0,SourceProviders.deadlineAfter(1000));
        require(visited.size()==1&&result.equals(List.of(1)),"viable primary short-circuits");
        try{
            SourceProviders.firstViable(provider->{throw new InterruptedException();},n->true,SourceProviders.deadlineAfter(1000));
            throw new AssertionError("interruption must propagate");
        }catch(InterruptedException expected){require(Thread.interrupted(),"interrupt restored");}
        System.out.println("PASS: bounded playback provider policy");
    }
}
