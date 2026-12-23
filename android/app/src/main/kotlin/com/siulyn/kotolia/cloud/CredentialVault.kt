package com.siulyn.kotolia.cloud

import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

internal interface CredentialStorage {
    fun seal(endpoint: String, credential: Credential): String
    fun open(endpoint: String, encoded: String): Credential
    fun delete()
}

/** Android Keystore owns the non-exportable AES key. Ciphertext is bound to the exact destination. */
internal class CredentialVault(private val alias: String = "subtitle-translation-v1") : CredentialStorage {

    private fun store() = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }

    private fun key(create: Boolean): SecretKey {
        val existing = store().getKey(alias, null) as? SecretKey
        if (existing != null) return existing
        if (!create) throw CloudFailure(CloudIssue.Credential)
        val generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
        generator.init(
            KeyGenParameterSpec.Builder(alias, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setKeySize(256)
                .build(),
        )
        return generator.generateKey()
    }

    override fun seal(endpoint: String, credential: Credential): String = encrypt(endpoint, credential.token)

    fun encrypt(endpoint: String, value: String): String {
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, key(true))
        cipher.updateAAD(endpoint.toByteArray())
        if (cipher.iv.size != 12) throw CloudFailure(CloudIssue.Storage)
        val raw = value.toByteArray()
        return try {
            Base64.encodeToString(cipher.iv + cipher.doFinal(raw), Base64.NO_WRAP)
        } finally { raw.fill(0) }
    }

    override fun open(endpoint: String, encoded: String): Credential = Credential(decrypt(endpoint, encoded))

    fun decrypt(endpoint: String, encoded: String): String {
        val bytes = Base64.decode(encoded, Base64.NO_WRAP)
        if (bytes.size <= 28) throw CloudFailure(CloudIssue.Credential)
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.DECRYPT_MODE, key(false), GCMParameterSpec(128, bytes, 0, 12))
        cipher.updateAAD(endpoint.toByteArray())
        val raw = cipher.doFinal(bytes, 12, bytes.size - 12)
        return try { raw.decodeToString() } finally { raw.fill(0) }
    }

    override fun delete() {
        val keys = store()
        if (keys.containsAlias(alias)) keys.deleteEntry(alias)
    }
}
