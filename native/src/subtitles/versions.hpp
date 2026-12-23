#pragma once
#include "database/database.hpp"

namespace kt {
struct TranslationPlan {
    string version;
    int64_t cue = 0;
    J rows = J::array();
    int required = 0, translated = 0;
};

string prompt_version(const J &request, string base);
void save_source(Database &db, const J &q, J rows, J *regenerated = nullptr);
void supersede_translation(Database &db, const string &media);

// Hardware affects execution and provenance, not the meaning of a translation.
string compatible_translation(Database &db, const string &run, const string &model,
                              const string &revision, const string &style, const string &target,
                              const string &prompt, const string &selected);

// Call inside a transaction. Source utterances are immutable across edits.
TranslationPlan prepare_version(Database &db, const J &q, const string &revision, const string &prompt);
bool write_line(Database &db, const string &run, const string &tr, int64_t cue, const string &text);
void update_translation_status(Database &db, const string &tr);
J edit_translation(Database &db, const J &q);
void resume_translation(Database &db, const string &run);
bool translation_paused(Database &db, const string &run);
} // namespace kt
