package com.siulyn.kotolia.models

import com.siulyn.kotolia.core.ModelRecord
import com.siulyn.kotolia.core.RowData
import com.siulyn.kotolia.core.list
import com.siulyn.kotolia.core.s

/** A download names exact models, even if the user later changes a playback preference. */
internal class ModelPlan private constructor(
    val key: String,
    val members: List<ModelRecord>,
    val activate: Boolean,
) {
    val remaining get() = members.downloadBytes
    val space get() = members.missing.sumOf { it.installBytes }
    val available get() = members.isNotEmpty() && members.none { it.unavailable }

    companion object {
        fun prepare(models: List<ModelRecord>) =
            ModelPlan("prepare:" + models.joinToString(",") { it.id }, models, false)

        fun select(model: ModelRecord) = ModelPlan("select:" + model.id, listOf(model), true)

        fun resolve(key: String, catalog: List<ModelRecord>, packs: List<RowData>): ModelPlan? {
            val ids = when {
                key.startsWith("prepare:") -> key.substringAfter(':').split(',')
                key.startsWith("select:") -> listOf(key.substringAfter(':'))
                else -> packs.find { it.s("id") == key }?.list("members")?.map { it.s("id") } ?: return null
            }
            val members = ids.map { id -> catalog.firstOrNull { it.id == id } ?: return null }
            return ModelPlan(key, members, !key.startsWith("prepare:")).takeIf { it.available }
        }
    }
}

internal fun ModelHost.modelPlan(key: String): ModelPlan? =
    ModelPlan.resolve(key, models, state.modelPacks)
