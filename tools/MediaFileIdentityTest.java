package gg.isme.tv;

/** Synthetic release labels only. No external media or network. */
public final class MediaFileIdentityTest {
    private static void check(boolean condition, String label) {
        if (!condition) throw new AssertionError(label);
    }

    public static void main(String[] args) {
        check(MediaFileIdentity.conflictingYear("[FixtureGroup] The Example.1997.1080p.mp4",
            "The Example", "2026"), "prefixed wrong remake");
        check(!MediaFileIdentity.conflictingYear("The Example.2026.1080p.mp4",
            "The Example", "2026"), "matching year");
        check(MediaFileIdentity.movieEvidence("The Example.2026.1080p.mp4",
            "The Example", "2026"), "title and year corroborate");
        // A correct-looking label is not evidence of the video content.
        // Runtime and independently trusted provenance must remain separate.
        String misleadingLabel="The Example.2026.1080p.mp4";
        check(MediaFileIdentity.movieEvidence(misleadingLabel,"The Example","2026"),
            "misleading label cannot be distinguished by filename alone");
        check(!MediaFileIdentity.movieEvidence("The Example.1080p.mp4",
            "The Example", "2026"), "unknown year");
        check(!MediaFileIdentity.movieEvidence("The Example Returns.2026.mp4",
            "The Example", "2026"), "longer title");
        check(!MediaFileIdentity.movieEvidence("Unrelated.2026.mp4",
            "The Example", "2026"), "unrelated title");
        check(!MediaFileIdentity.movieEvidence("The Example.2026.mp4",
            "The Example", ""), "missing expected year");
        check(MediaFileIdentity.conflictingYear("1917.2019.mp4", "1917", "2025"),
            "numeric movie title");
        check(MediaFileIdentity.conflictingEpisode("Fixture.S01E03.720p.mp4",
            "tt1234567:1:2"), "wrong episode");
        String future=java.time.LocalDate.now().plusDays(1).toString();
        check(MediaFileIdentity.comingSoon("",future,false),"future movie");
        check(MediaFileIdentity.comingSoon("",future,true),"future episode");
        check(!MediaFileIdentity.comingSoon("2099","",true),"series year not episode date");
        check(!MediaFileIdentity.comingSoon("","",false),"unknown date");
        System.out.println("MediaFileIdentityTest passed");
    }
}
