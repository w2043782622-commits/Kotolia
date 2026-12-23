package com.siulyn.kotolia.cloud

import com.siulyn.kotolia.MemorySettings
import com.siulyn.kotolia.core.RowData
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import kotlinx.coroutines.*
import org.junit.Assert.*
import org.junit.Test

class CloudServiceTest {
    private class TestVault : CredentialStorage {
        val keys = mutableMapOf<String, Pair<String, Credential>>()
        var beforeSeal: () -> Unit = {}
        override fun seal(endpoint: String, credential: Credential): String {
            beforeSeal()
            val id = "sealed-${keys.size}"
            keys[id] = endpoint to credential
            return id
        }
        override fun open(endpoint: String, encoded: String): Credential =
            keys.getValue(encoded).also { check(it.first == endpoint) }.second

        override fun delete() { keys.clear() }
    }

    private val noNetwork = object : CloudTransport {
        override suspend fun complete(endpoint: String, credential: Credential, body: RowData): RowData =
            error("Unexpected transmission")
        override suspend fun models(endpoint: String, credential: Credential): RowData =
            error("Unexpected transmission")
    }

    private val settings = MemorySettings()
    private val vault = TestVault()
    private val service = CloudService(settings.prefs, noNetwork, vault)
    private val profile = CloudProfile(revision = "b".repeat(64))

    @Test fun savingIsAtomicAndTheCredentialIsBoundToTheExactDestination() = runBlocking {
        assertFalse(service.enabled)
        service.save(profile, "synthetic-first", false)
        assertEquals(1, settings.writes)
        assertFalse(settings.data.values.any { it.toString().contains("synthetic-first") })
        val reopened = CloudService(settings.prefs, noNetwork, vault)
        assertFalse(reopened.enabled)
        assertEquals("synthetic-first", reopened.credential(profile.address).token)
        val mismatch = runCatching { reopened.credential("https://different.test/v1/chat/completions") }.exceptionOrNull()
        assertEquals(CloudIssue.Credential, (mismatch as CloudFailure).issue)
        reopened.save(profile, "", true)
        assertTrue(reopened.enabled)
        assertEquals(2, settings.writes)
        reopened.delete()
        assertNull(reopened.profile)
        assertTrue(settings.data.isEmpty())
        assertTrue(vault.keys.isEmpty())
    }

    @Test fun storageFailureRetainsThePriorProfileAndCredential() = runBlocking {
        service.save(profile, "synthetic-first", true)
        vault.beforeSeal = { throw IllegalStateException("Storage unavailable") }
        val failed = runCatching { service.save(profile.copy(name = "Second"), "synthetic-second", false) }
        assertEquals(CloudIssue.Storage, (failed.exceptionOrNull() as CloudFailure).issue)
        assertEquals(1, settings.writes)
        assertEquals(profile, service.profile)
        assertTrue(service.enabled)
        assertEquals("synthetic-first", service.credential(profile.address).token)
    }

    @Test fun disablingDuringEncryptionCannotReenableTheService() = runBlocking {
        service.save(profile, "synthetic-first", true)
        val started = CompletableDeferred<Unit>()
        val release = CountDownLatch(1)
        vault.beforeSeal = {
            started.complete(Unit)
            check(release.await(3, TimeUnit.SECONDS))
        }
        val saving = launch { service.save(profile.copy(name = "Second"), "synthetic-second", true) }
        started.await()
        service.disable()
        release.countDown()
        saving.join()
        assertTrue(saving.isCancelled)
        val reopened = CloudService(settings.prefs, noNetwork, vault)
        assertFalse(reopened.enabled)
        assertEquals(profile, reopened.profile)
        assertEquals("synthetic-first", reopened.credential(profile.address).token)
    }

    @Test fun cancellingTheEditorDoesNotReplaceTheSavedProfile() = runBlocking {
        service.save(profile, "synthetic-first", false)
        val started = CompletableDeferred<Unit>()
        val release = CountDownLatch(1)
        vault.beforeSeal = {
            started.complete(Unit)
            check(release.await(3, TimeUnit.SECONDS))
        }
        val saving = launch { service.save(profile.copy(name = "Second"), "synthetic-second", true) }
        started.await()
        saving.cancel()
        release.countDown()
        saving.join()
        assertEquals(1, settings.writes)
        assertFalse(service.enabled)
        assertEquals(profile, service.profile)
    }

    @Test fun disablingCancelsTheActiveWorkerBeforeOtherWorkCanBeIssued() = runBlocking {
        service.save(profile, "synthetic-first", true)
        val started = CompletableDeferred<Unit>()
        val worker = launch {
            service.whileEnabled {
                started.complete(Unit)
                awaitCancellation()
            }
        }
        started.await()
        service.disable()
        worker.join()
        assertTrue(worker.isCancelled)
        service.whileEnabled { fail("Disabled service dispatched work") }
    }

    @Test fun addingAndRemovingProfilesKeepsTheActiveKeySeparateEvenOnOneHost() = runBlocking {
        val a = service.save(profile, "first-key", true, null)
        val other = profile.copy(name = "second")
        val b = service.save(other, "second-key", false, null)
        assertTrue(service.enabled)
        assertEquals(a, service.selectedId)
        val reopened = CloudService(settings.prefs, noNetwork, vault)
        assertEquals(2, reopened.profiles.size)
        assertEquals("first-key", reopened.credential(profile.address).token)
        assertTrue(runCatching { reopened.credential(profile.address, "", null) }.isFailure)
        reopened.save(other, "", true, b)
        assertEquals("second-key", reopened.credential(profile.address).token)
        reopened.delete(a)
        assertTrue(reopened.enabled)
        assertEquals("second-key", reopened.credential(profile.address).token)
        reopened.delete(b)
        assertTrue(vault.keys.isEmpty())
    }

    @Test fun deletingActiveServiceNeverEnablesAnotherWithoutConsent() = runBlocking {
        val a = service.save(profile, "first-key", true, null)
        val b = service.save(profile.copy(name = "second"), "second-key", false, null)
        service.delete(a)
        val reopened = CloudService(settings.prefs, noNetwork, vault)
        assertFalse(reopened.enabled)
        assertEquals(setOf(b), reopened.profiles.keys)
        assertEquals("second-key", reopened.credential(profile.address, id = b).token)
    }
}
