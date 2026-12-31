package com.wallforge

import `in`.dragonbra.javasteam.enums.EResult
import `in`.dragonbra.javasteam.protobufs.steamclient.SteammessagesAuthSteamclient.EAuthSessionGuardType as GuardType
import `in`.dragonbra.javasteam.steam.authentication.AuthenticationException
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.delay
import kotlinx.coroutines.withTimeoutOrNull

internal class SteamGuard(
    methods: List<GuardType>,
    private val update: (String, String, String) -> Unit,
) {
    val mobile = GuardType.k_EAuthSessionGuardType_DeviceConfirmation in methods
    private val type = methods.firstOrNull {
        it == GuardType.k_EAuthSessionGuardType_DeviceCode || it == GuardType.k_EAuthSessionGuardType_EmailCode
    }
    private val email = type == GuardType.k_EAuthSessionGuardType_EmailCode
    val supported = mobile || type != null
    @Volatile private var pending: CompletableDeferred<String>? = null
    val codeKind: String? get() = if (pending == null) null else if (email) "email" else "device"

    fun start() {
        if (type != null) pending = CompletableDeferred()
        if (mobile) update("confirm", "请切换到 Steam 手机应用确认登录", "")
        else update("code", if (email) "请输入 Steam 发到邮箱的验证码" else "请输入 Steam 令牌验证码", "")
    }

    fun submit(value: String): Boolean {
        val code = value.trim().uppercase()
        return code.matches(Regex("[A-Z0-9]{5}")) && pending?.complete(code) == true
    }

    fun clear() {
        pending?.cancel()
        pending = null
    }

    // 手机确认与手输码共享同一次登录。等待输入时仍按 Steam 给出的间隔查询手机确认。
    suspend fun beforePoll(intervalMs: Long, send: suspend (String, GuardType) -> Unit): Boolean {
        val input = pending
        if (input == null || type == null) {
            delay(intervalMs)
            return true
        }
        val value = if (mobile) withTimeoutOrNull(intervalMs) { input.await() } ?: return true
            else input.await()
        pending = null
        update("connecting", "正在验证 Steam 验证码", "")
        try {
            send(value, type)
        } catch (error: AuthenticationException) {
            if (error.result != EResult.TwoFactorCodeMismatch && error.result != EResult.InvalidLoginAuthCode) {
                throw error
            }
            pending = CompletableDeferred()
            update("code", "验证码有误，请重新输入", "")
            return false
        }
        return true
    }
}
