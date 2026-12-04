#ifdef __ANDROID__
#include <jni.h>
#include <stdbool.h>
#include <stdint.h>
#include <string.h>

static JavaVM *g_vm = NULL;
static jobject g_activity = NULL;
static jclass g_bridge_class = NULL;

static JNIEnv *garnet_pgs_env(bool *attached) {
    *attached = false;
    if (!g_vm) return NULL;
    JNIEnv *env = NULL;
    if ((*g_vm)->GetEnv(g_vm, (void **)&env, JNI_VERSION_1_6) == JNI_EDETACHED) {
        if ((*g_vm)->AttachCurrentThread(g_vm, &env, NULL) == 0) {
            *attached = true;
        }
    }
    return env;
}

static void garnet_pgs_detach(bool attached) {
    if (attached && g_vm) (*g_vm)->DetachCurrentThread(g_vm);
}

void garnet_pgs_bind_android(JavaVM *vm, jobject activity) {
    g_vm = vm;
    bool attached = false;
    JNIEnv *env = garnet_pgs_env(&attached);
    if (!env) return;
    if (g_activity) (*env)->DeleteGlobalRef(env, g_activity);
    g_activity = (*env)->NewGlobalRef(env, activity);
    jclass local = (*env)->FindClass(env, "org/garnet/playgames/GarnetPlayGamesBridge");
    if (local) {
        if (g_bridge_class) (*env)->DeleteGlobalRef(env, g_bridge_class);
        g_bridge_class = (jclass)(*env)->NewGlobalRef(env, local);
        (*env)->DeleteLocalRef(env, local);
        jmethodID init_m = (*env)->GetStaticMethodID(env, g_bridge_class, "initialize", "(Landroid/app/Activity;)V");
        if (init_m) (*env)->CallStaticVoidMethod(env, g_bridge_class, init_m, g_activity);
    }
    garnet_pgs_detach(attached);
}

bool garnet_pgs_is_authenticated(void) {
    bool attached = false;
    JNIEnv *env = garnet_pgs_env(&attached);
    if (!env || !g_bridge_class) return false;
    jmethodID m = (*env)->GetStaticMethodID(env, g_bridge_class, "isAuthenticated", "()Z");
    bool result = m ? (bool)(*env)->CallStaticBooleanMethod(env, g_bridge_class, m) : false;
    garnet_pgs_detach(attached);
    return result;
}

void garnet_pgs_sign_in(void) {
    bool attached = false;
    JNIEnv *env = garnet_pgs_env(&attached);
    if (!env || !g_bridge_class || !g_activity) return;
    jmethodID m = (*env)->GetStaticMethodID(env, g_bridge_class, "signIn", "(Landroid/app/Activity;)V");
    if (m) (*env)->CallStaticVoidMethod(env, g_bridge_class, m, g_activity);
    garnet_pgs_detach(attached);
}

bool garnet_pgs_unlock_achievement(const char *id) {
    bool attached = false;
    JNIEnv *env = garnet_pgs_env(&attached);
    if (!env || !g_bridge_class || !g_activity || !id) return false;
    jmethodID m = (*env)->GetStaticMethodID(env, g_bridge_class, "unlockAchievement", "(Landroid/app/Activity;Ljava/lang/String;)Z");
    jstring jid = (*env)->NewStringUTF(env, id);
    bool ok = m ? (bool)(*env)->CallStaticBooleanMethod(env, g_bridge_class, m, g_activity, jid) : false;
    (*env)->DeleteLocalRef(env, jid);
    garnet_pgs_detach(attached);
    return ok;
}

bool garnet_pgs_submit_score(const char *board, int64_t score) {
    bool attached = false;
    JNIEnv *env = garnet_pgs_env(&attached);
    if (!env || !g_bridge_class || !g_activity || !board) return false;
    jmethodID m = (*env)->GetStaticMethodID(env, g_bridge_class, "submitScore", "(Landroid/app/Activity;Ljava/lang/String;J)Z");
    jstring jboard = (*env)->NewStringUTF(env, board);
    bool ok = m ? (bool)(*env)->CallStaticBooleanMethod(env, g_bridge_class, m, g_activity, jboard, (jlong)score) : false;
    (*env)->DeleteLocalRef(env, jboard);
    garnet_pgs_detach(attached);
    return ok;
}
#endif
