#include <napi/native_api.h>
#include <cerrno>
#include <cstdlib>
#include <cstring>
#include <dlfcn.h>
#include <fcntl.h>
#include <string>
#include <sys/types.h>
#include <unistd.h>
#include <vector>

static std::string GetString(napi_env env, napi_value v) {
    size_t len = 0;
    napi_get_value_string_utf8(env, v, nullptr, 0, &len);
    std::string s(len, '\0');
    if (len > 0) {
        napi_get_value_string_utf8(env, v, &s[0], len + 1, &len);
    }
    return s;
}

static napi_value MakeString(napi_env env, const std::string &s) {
    napi_value v = nullptr;
    napi_create_string_utf8(env, s.c_str(), s.size(), &v);
    return v;
}

static napi_value Spawn(napi_env env, napi_callback_info info) {
    size_t argc = 4;
    napi_value argv[4] = {nullptr, nullptr, nullptr, nullptr};
    napi_get_cb_info(env, info, &argc, argv, nullptr, nullptr);

    std::string path = GetString(env, argv[0]);
    std::vector<std::string> argsStr;
    if (argc > 1 && argv[1] != nullptr) {
        uint32_t n = 0;
        napi_get_array_length(env, argv[1], &n);
        for (uint32_t i = 0; i < n; i++) {
            napi_value item = nullptr;
            napi_get_element(env, argv[1], i, &item);
            argsStr.push_back(GetString(env, item));
        }
    }
    std::string cwd = argc > 2 ? GetString(env, argv[2]) : "";
    std::string logPath = argc > 3 ? GetString(env, argv[3]) : "";

    std::vector<char *> argvC;
    argvC.push_back(const_cast<char *>(path.c_str()));
    for (auto &a : argsStr) {
        argvC.push_back(const_cast<char *>(a.c_str()));
    }
    argvC.push_back(nullptr);

    pid_t pid = fork();
    if (pid == 0) {
        setsid();
        if (!cwd.empty()) {
            chdir(cwd.c_str());
        }
        if (!logPath.empty()) {
            int fd = open(logPath.c_str(), O_WRONLY | O_CREAT | O_APPEND, 0644);
            if (fd >= 0) {
                dup2(fd, STDOUT_FILENO);
                dup2(fd, STDERR_FILENO);
                if (fd > STDERR_FILENO) close(fd);
            }
        }
        execv(path.c_str(), argvC.data());
        _exit(127);
    }

    napi_value res = nullptr;
    if (pid < 0) {
        napi_create_int32(env, -errno, &res);
    } else {
        napi_create_int32(env, static_cast<int32_t>(pid), &res);
    }
    return res;
}

static napi_value CallGoHello(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value argv[1] = {nullptr};
    napi_get_cb_info(env, info, &argc, argv, nullptr, nullptr);
    std::string lib = GetString(env, argv[0]);
    void *h = dlopen(lib.c_str(), RTLD_NOW | RTLD_GLOBAL);
    if (!h) {
        const char *e = dlerror();
        return MakeString(env, std::string("dlopen failed: ") + (e ? e : "unknown"));
    }
    typedef char *(*HelloFn)();
    HelloFn fn = reinterpret_cast<HelloFn>(dlsym(h, "GoHello"));
    if (!fn) {
        const char *e = dlerror();
        return MakeString(env, std::string("dlsym GoHello failed: ") + (e ? e : "unknown"));
    }
    char *r = fn();
    std::string out = r ? r : "(null)";
    if (r) free(r);
    return MakeString(env, out);
}

static napi_value GoServe(napi_env env, napi_callback_info info) {
    size_t argc = 2;
    napi_value argv[2] = {nullptr, nullptr};
    napi_get_cb_info(env, info, &argc, argv, nullptr, nullptr);
    std::string lib = GetString(env, argv[0]);
    int32_t port = 0;
    napi_get_value_int32(env, argv[1], &port);
    void *h = dlopen(lib.c_str(), RTLD_NOW | RTLD_GLOBAL);
    if (!h) {
        const char *e = dlerror();
        return MakeString(env, std::string("dlopen failed: ") + (e ? e : "unknown"));
    }
    typedef char *(*ServeFn)(int);
    ServeFn fn = reinterpret_cast<ServeFn>(dlsym(h, "GoServe"));
    if (!fn) {
        const char *e = dlerror();
        return MakeString(env, std::string("dlsym GoServe failed: ") + (e ? e : "unknown"));
    }
    char *r = fn(port);
    std::string out = r ? r : "(null)";
    if (r) free(r);
    return MakeString(env, out);
}

static napi_value AxonHubStartNapi(napi_env env, napi_callback_info info) {
    size_t argc = 4;
    napi_value argv[4] = {nullptr, nullptr, nullptr, nullptr};
    napi_get_cb_info(env, info, &argc, argv, nullptr, nullptr);
    std::string lib = GetString(env, argv[0]);
    std::string dataDir = GetString(env, argv[1]);
    int32_t port = 8090;
    napi_get_value_int32(env, argv[2], &port);
    std::string importUrl = argc > 3 ? GetString(env, argv[3]) : "";
    void *h = dlopen(lib.c_str(), RTLD_NOW | RTLD_GLOBAL);
    if (!h) {
        const char *e = dlerror();
        return MakeString(env, std::string("dlopen failed: ") + (e ? e : "unknown"));
    }
    typedef char *(*StartFn)(const char *, int, const char *);
    StartFn fn = reinterpret_cast<StartFn>(dlsym(h, "AxonHubStart"));
    if (!fn) {
        const char *e = dlerror();
        return MakeString(env, std::string("dlsym AxonHubStart failed: ") + (e ? e : "unknown"));
    }
    char *r = fn(dataDir.c_str(), port, importUrl.c_str());
    std::string out = r ? r : "(null)";
    if (r) free(r);
    return MakeString(env, out);
}

EXTERN_C_START
static napi_value Init(napi_env env, napi_value exports) {
    napi_property_descriptor desc[] = {
        {"spawn", nullptr, Spawn, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"callGoHello", nullptr, CallGoHello, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"goServe", nullptr, GoServe, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"axonHubStart", nullptr, AxonHubStartNapi, nullptr, nullptr, nullptr, napi_default, nullptr},
    };
    napi_define_properties(env, exports, sizeof(desc) / sizeof(desc[0]), desc);
    return exports;
}
EXTERN_C_END

static napi_module axonhubNativeModule = {
    .nm_version = 1,
    .nm_flags = 0,
    .nm_filename = nullptr,
    .nm_register_func = Init,
    .nm_modname = "axonhub_native",
    .nm_priv = nullptr,
    .reserved = {0},
};

extern "C" __attribute__((constructor)) void RegisterAxonhubNativeModule(void) {
    napi_module_register(&axonhubNativeModule);
}
