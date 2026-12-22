# SteamUnifiedMessages.createService looks up these constructors by reflection.
-keep class in.dragonbra.javasteam.rpc.service.Authentication,
            in.dragonbra.javasteam.rpc.service.Player,
            in.dragonbra.javasteam.rpc.service.PublishedFile,
            in.dragonbra.javasteam.rpc.service.ContentServerDirectory {
    public <init>(in.dragonbra.javasteam.steam.handlers.steamunifiedmessages.SteamUnifiedMessages);
}

# MsgBase constructs headers by class. ClientMsgProtobuf calls newBuilder() by
# name, and the full protobuf runtime resolves accessors on messages and builders.
-keep,allowobfuscation class in.dragonbra.javasteam.generated.** {
    public <init>();
}
-keepclassmembers class in.dragonbra.javasteam.protobufs.** {
    public <methods>;
}

# JavaSteam loads the Android provider by name. JCA also resolves its mappings
# and cipher implementations by name for password login.
-keep class org.spongycastle.jce.provider.BouncyCastleProvider,
            org.spongycastle.jcajce.provider.** {
    public <init>();
}
