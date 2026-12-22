package com.wallforge

import java.net.InetAddress

internal object EndpointNames {
    val trialAddress: InetAddress? = null
    private val names = mutableMapOf<Any, Int>()
    @Synchronized private fun alias(value: Any) = names.getOrPut(value) { names.size + 1 }
    fun host(value: String) = "域名${alias(value)}"
    fun address(value: InetAddress?) = value?.let { "地址${alias(it)}" } ?: "?"
}
