package com.wallforge

import `in`.dragonbra.javasteam.steam.CMClient
import `in`.dragonbra.javasteam.steam.steamclient.SteamClient
import `in`.dragonbra.javasteam.util.log.LogListener

// JavaSteam can disconnect inside a handler. Never forward SDK text, packet data or exceptions.
internal object SteamDiagnostics : LogListener {
    override fun onLog(clazz: Class<*>, message: String?, throwable: Throwable?) {
        if (clazz == SteamClient::class.java && message?.startsWith("Unhandled exception from ") == true) {
            AppLog.write(Diagnostic(Event.HANDLER, throwable?.let(Fault::of) ?: Fault.OTHER))
        } else if (clazz == CMClient::class.java && message?.startsWith("handleLogOnResponse got response:") == true) {
            AppLog.record(Event.RESPONSE)
        }
    }

    override fun onError(clazz: Class<*>, message: String?, throwable: Throwable?) {
        if (clazz == CMClient::class.java && throwable != null) {
            AppLog.record(Event.CLIENT, throwable)
        }
    }
}
