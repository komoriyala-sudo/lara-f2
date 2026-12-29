/*
 * zsign_shim.cpp — C ABI around zsign (zhlynn/zsign, MIT) for Endorphin.
 * Unzips the input IPA, signs the app folder, re-zips to output path.
 */
#include "zsign_shim.h"

#include "bundle.h"
#include "openssl.h"
#include "archive.h"
#include "fs.h"

#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>

namespace {

std::string S(const char *p) { return p ? std::string(p) : std::string(); }

void SetErr(char **out, const std::string &msg) {
    if (!out) return;
    char *copy = static_cast<char *>(std::malloc(msg.size() + 1));
    if (!copy) return;
    std::memcpy(copy, msg.c_str(), msg.size() + 1);
    *out = copy;
}

void SetStr(char **out, const std::string &msg) {
    if (!out) return;
    char *copy = static_cast<char *>(std::malloc(msg.size() + 1));
    if (!copy) return;
    std::memcpy(copy, msg.c_str(), msg.size() + 1);
    *out = copy;
}

} // namespace

extern "C" int zs_sign_ipa(const char *input_ipa,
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
                           char **error_out)
{
    if (error_out) *error_out = nullptr;

    if (!input_ipa || !*input_ipa) {
        SetErr(error_out, "缺少输入 IPA 路径");
        return 0;
    }
    if (!output_ipa || !*output_ipa) {
        SetErr(error_out, "缺少输出 IPA 路径");
        return 0;
    }
    if (!tmp_dir || !*tmp_dir) {
        SetErr(error_out, "缺少临时目录");
        return 0;
    }
    if (!p12_path || !*p12_path) {
        SetErr(error_out, "缺少 p12 证书路径");
        return 0;
    }
    if (!provision_path || !*provision_path) {
        SetErr(error_out, "缺少 mobileprovision 描述文件");
        return 0;
    }

    try {
        ZSignAsset asset;
        if (!asset.Init(std::string(),
                        S(p12_path),
                        S(provision_path),
                        S(entitlements_path),
                        S(password),
                        false,
                        false,
                        false)) {
            SetErr(error_out, "证书或描述文件加载失败：检查 p12 密码、Team ID 是否匹配、描述文件是否过期");
            return 0;
        }

        std::string folder = std::string(tmp_dir) + "/zs_work";
        ZFile::RemoveFolder(folder.c_str());
        ZFile::CreateFolder(folder.c_str());
        if (!Zip::Extract(input_ipa, folder.c_str())) {
            SetErr(error_out, "IPA 解压失败");
            ZFile::RemoveFolder(folder.c_str());
            return 0;
        }

        ZBundle bundle;
        bundle.m_bRemoveWatchApp = (remove_watch != 0);
        bundle.m_bEnableDocuments = false;

        const std::string bid = S(bundle_id);
        const std::string bver = S(bundle_version);
        const std::string dname = S(display_name);
        const std::vector<std::string> noDylibs;
        const std::vector<std::string> noRemoves;

        bool ok = bundle.SignFolder(&asset, folder, bid, bver, dname,
                                    noDylibs, noRemoves,
                                    true,
                                    false,
                                    false,
                                    false);
        if (!ok) {
            SetErr(error_out, "zsign 签名失败（检查 bundle id / entitlements 是否与描述文件匹配）");
            ZFile::RemoveFolder(folder.c_str());
            return 0;
        }

        size_t pos = bundle.m_strAppFolder.rfind("Payload");
        if (pos == std::string::npos || pos == 0) {
            SetErr(error_out, "签名完成但找不到 Payload 目录");
            ZFile::RemoveFolder(folder.c_str());
            return 0;
        }
        std::string base = bundle.m_strAppFolder.substr(0, pos - 1);
        if (!Zip::Archive(base.c_str(), output_ipa, 0)) {
            SetErr(error_out, "输出 IPA 打包失败");
            ZFile::RemoveFolder(folder.c_str());
            return 0;
        }
        ZFile::RemoveFolder(folder.c_str());
        return 1;
    } catch (...) {
        SetErr(error_out, "zsign shim 异常");
        return 0;
    }
}

extern "C" int zs_inspect_cert(const char *p12_path,
                               const char *password,
                               const char *provision_path,
                               char **cn_out,
                               char **team_out,
                               char **appid_out,
                               char **error_out)
{
    if (cn_out) *cn_out = nullptr;
    if (team_out) *team_out = nullptr;
    if (appid_out) *appid_out = nullptr;
    if (error_out) *error_out = nullptr;
    if (!p12_path || !*p12_path) { SetErr(error_out, "缺少 p12 证书路径"); return 0; }
    if (!provision_path || !*provision_path) { SetErr(error_out, "缺少 mobileprovision 描述文件"); return 0; }
    try {
        ZSignAsset asset;
        if (!asset.Init(std::string(),
                        S(p12_path),
                        S(provision_path),
                        std::string(),
                        S(password),
                        false,
                        false,
                        false)) {
            SetErr(error_out, "证书解析失败：请检查 p12 密码是否正确、描述文件是否有效且与证书匹配");
            return 0;
        }
        if (cn_out) SetStr(cn_out, asset.m_strSubjectCN);
        if (team_out) SetStr(team_out, asset.m_strTeamId);
        if (appid_out) SetStr(appid_out, asset.m_strApplicationId);
        return 1;
    } catch (...) {
        SetErr(error_out, "证书解析异常");
        return 0;
    }
}

extern "C" void zs_free(char *ptr) {
    if (ptr) std::free(ptr);
}
