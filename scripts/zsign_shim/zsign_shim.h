/*
 * zsign_shim.h — C ABI around zsign (zhlynn/zsign, MIT) for Endorphin.
 */
#ifndef ZSIGN_SHIM_H
#define ZSIGN_SHIM_H

#ifdef __cplusplus
extern "C" {
#endif

int zs_sign_ipa(const char *input_ipa,
                const char *output_ipa,
                const char *tmp_dir,
                const char *p12_path,
                const char *password,
                const char *provision_path,
                const char *entitlements_path,
                const char *bundle_id,
                const char *bundle_version,
                const char *display_name,
                int remove_watch,
                char **error_out);

void zs_free(char *ptr);

/* Inspect a p12 + mobileprovision pair with zsign's OpenSSL code.
 * Returns 1 on success (cn_out / team_out / appid_out filled, each malloc'd; free with zs_free).
 * Returns 0 on failure with error_out set. */
int zs_inspect_cert(const char *p12_path,
                    const char *password,
                    const char *provision_path,
                    char **cn_out,
                    char **team_out,
                    char **appid_out,
                    char **error_out);

#ifdef __cplusplus
}
#endif

#endif /* ZSIGN_SHIM_H */
