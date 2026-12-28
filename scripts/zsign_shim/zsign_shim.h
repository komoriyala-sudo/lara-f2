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

#ifdef __cplusplus
}
#endif

#endif /* ZSIGN_SHIM_H */
