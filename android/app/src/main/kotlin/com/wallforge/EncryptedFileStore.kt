package com.wallforge

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.AtomicFile
import java.io.IOException
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

private const val IV_BYTES = 12
private const val TAG_BITS = 128
internal class TruncatedEncryptedFile : IOException()

internal fun decryptStoredFile(encrypted: ByteArray, key: () -> SecretKey): ByteArray {
    if (encrypted.size < IV_BYTES + TAG_BITS / 8) throw TruncatedEncryptedFile()
    val cipher = Cipher.getInstance("AES/GCM/NoPadding")
    cipher.init(Cipher.DECRYPT_MODE, key(), GCMParameterSpec(TAG_BITS, encrypted, 0, IV_BYTES))
    return cipher.doFinal(encrypted, IV_BYTES, encrypted.size - IV_BYTES)
}

class EncryptedFileStore(context: Context, name: String, private val alias: String) {
    private val file = AtomicFile(context.noBackupFilesDir.resolve(name))

    private fun key(): SecretKey {
        val store = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        (store.getKey(alias, null) as? SecretKey)?.let { return it }
        val generator = KeyGenerator.getInstance("AES", "AndroidKeyStore")
        generator.init(
            KeyGenParameterSpec.Builder(
                alias,
                KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT,
            ).setBlockModes("GCM").setEncryptionPaddings("NoPadding").build(),
        )
        return generator.generateKey()
    }

    @Synchronized
    fun write(data: ByteArray) {
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, key())
        val stream = file.startWrite()
        try {
            stream.write(cipher.iv)
            stream.write(cipher.doFinal(data))
            file.finishWrite(stream)
        } catch (e: Exception) {
            file.failWrite(stream)
            throw e
        }
    }

    @Synchronized
    fun read(): ByteArray? {
        if (!file.baseFile.exists()) return null
        return decryptStoredFile(file.readFully(), ::key)
    }

    @Synchronized
    fun clear() = file.delete()
}
