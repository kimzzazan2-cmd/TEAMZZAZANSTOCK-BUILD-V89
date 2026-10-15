package kr.pe.teamzzazan.stock;

import android.content.Context;
import android.os.Build;
import android.util.Base64;
import dalvik.system.InMemoryDexClassLoader;
import org.eclipse.jdt.core.compiler.batch.BatchCompiler;
import com.android.tools.r8.D8;
import com.android.tools.r8.D8Command;
import com.android.tools.r8.OutputMode;
import java.io.File;
import java.io.InputStream;
import java.io.PrintWriter;
import java.io.StringWriter;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.security.KeyFactory;
import java.security.MessageDigest;
import java.security.Signature;
import java.security.spec.X509EncodedKeySpec;
import java.util.ArrayList;
import java.util.List;
import java.util.Locale;

/** Compiles an authenticated Java feature source on the device, then loads its DEX in memory. */
public final class FeatureModuleRuntime {
    private static final String PUBLIC_KEY_B64 = "MIIBojANBgkqhkiG9w0BAQEFAAOCAY8AMIIBigKCAYEAkcouzbgqPpyeZbVOL63KKFaJBxXS8PuZpeBe5wTgPWC97StUOVeoiHygr5hxyKWhIld2nR7X7Na4WgRczzUh4FNOf7mTB9SPWOMcq2mISvEAlLjuEJ3wOs7w+k3mRCwvhKPeBpQEJgfTfvLvNrgNQuoqMOL5qISW0uD7d1kBX2rSyNRkfL7cQFvkQGGPC732C1/6MyXy42dcsILlqENwWnWXkVCHJlCKfjxtgslMQwf6H7KMsQqxzLsbg2NxdynxpdkuCazaoK2qc7+PrGsT/z/e3IZfhd4+dmShEmMvG/ZgbVH8yCunF6G07qm9+yBnUECmbTah23UA/qgc7oS78lecFUSa+OOXRmKLqn8dJ9/j+o/TBJcCVlpHEzkLu2w7+JHugz4mEss8EVtAcsZDJG9PSpbrkjbuJA7dN4mUi034MsO+gzlrHye6BKV8CqwVHU9sySEi7yXMfJ+9MnhszFqktBRt6Bw5VKRhAhQ9XDXSPtm8ZXIrOLw+2mbRyyu9AgMBAAE=";
    private static final String API_SOURCE =
            "package kr.pe.teamzzazan.stock;\n" +
            "import android.app.Activity;\n" +
            "import android.view.View;\n" +
            "import org.json.JSONObject;\n" +
            "public interface FeatureModule { String title(); View create(Activity host, JSONObject state); }\n";
    private FeatureModuleRuntime() {}

    public interface Progress {
        void update(int percent, String message);
    }

    private static void report(Progress progress, int percent, String message) {
        if (progress != null) progress.update(percent, message);
    }

    public static FeatureModule compile(Context context, long version, String source,
                                        String expectedSha, String signatureB64) throws Exception {
        return compile(context, version, source, expectedSha, signatureB64, null);
    }

    public static FeatureModule compile(Context context, long version, String source,
                                        String expectedSha, String signatureB64,
                                        Progress progress) throws Exception {
        report(progress, 15, "SHA-256 및 RSA 서명 검증");
        if (Build.VERSION.SDK_INT < 26) throw new IllegalStateException("Android 8.0+ required");
        if (version <= 0 || source == null || source.length() > 131072 || source.length() == 0)
            throw new IllegalArgumentException("invalid module size/version");
        byte[] sourceBytes = source.getBytes(StandardCharsets.UTF_8);
        String sha = hex(MessageDigest.getInstance("SHA-256").digest(sourceBytes));
        if (!sha.equalsIgnoreCase(expectedSha)) throw new SecurityException("source hash mismatch");
        byte[] publicDer = Base64.decode(PUBLIC_KEY_B64, Base64.DEFAULT);
        Signature verifier = Signature.getInstance("SHA256withRSA");
        verifier.initVerify(KeyFactory.getInstance("RSA").generatePublic(new X509EncodedKeySpec(publicDer)));
        verifier.update((version + "\n" + sha + "\n").getBytes(StandardCharsets.UTF_8));
        verifier.update(sourceBytes);
        if (!verifier.verify(Base64.decode(signatureB64, Base64.DEFAULT)))
            throw new SecurityException("module signature mismatch");
        if (!source.contains("class RemoteFeature") || !source.contains("implements FeatureModule"))
            throw new IllegalArgumentException("RemoteFeature entry point missing");

        report(progress, 25, "서명 확인 완료 · Java 소스 저장");

        File work = new File(context.getCacheDir(), "remote-feature-build-" + version);
        deleteTree(work);
        if (!work.mkdirs()) throw new IllegalStateException("cannot create build directory");
        try {
            File sources = new File(work, "src/kr/pe/teamzzazan/stock");
            File classes = new File(work, "classes");
            File dex = new File(work, "dex");
            if (!sources.mkdirs() || !classes.mkdirs() || !dex.mkdirs())
                throw new IllegalStateException("cannot create build folders");
            Path featurePath = new File(sources, "RemoteFeature.java").toPath();
            Path apiPath = new File(sources, "FeatureModule.java").toPath();
            Files.write(featurePath, sourceBytes);
            Files.write(apiPath, API_SOURCE.getBytes(StandardCharsets.UTF_8));
            File androidJar = new File(context.getCacheDir(), "remote-feature-android.jar");
            if (!androidJar.isFile() || androidJar.length() < 1000000L) {
                File pending = new File(context.getCacheDir(), "remote-feature-android.jar.tmp");
                try(InputStream input = context.getAssets().open("compiler/android.jar")) {
                    Files.copy(input, pending.toPath(), java.nio.file.StandardCopyOption.REPLACE_EXISTING);
                } catch (java.io.IOException missingCompilerAsset) {
                    throw new IllegalStateException("컴파일용 compiler/android.jar를 APK에서 읽지 못했습니다. " +
                            "GitHub 빌드 전에 prepare_compiler_assets.sh를 실행해야 합니다.", missingCompilerAsset);
                }
                if (pending.length() < 1000000L) throw new IllegalStateException("Android compile stubs missing");
                Files.move(pending.toPath(), androidJar.toPath(),
                        java.nio.file.StandardCopyOption.REPLACE_EXISTING);
            }
            StringWriter errors = new StringWriter();
            report(progress, 40, "ECJ 실행 · Java → .class 컴파일");
            String[] command = {"-1.8", "-proc:none", "-bootclasspath", androidJar.getAbsolutePath(),
                    "-classpath", androidJar.getAbsolutePath(), "-d", classes.getAbsolutePath(),
                    apiPath.toString(), featurePath.toString()};
            boolean compiled = BatchCompiler.compile(command, new PrintWriter(errors),
                    new PrintWriter(errors), null);
            if (!compiled) throw new IllegalArgumentException("Java compile: " + errors.toString());
            List<Path> classFiles = new ArrayList<>();
            try(java.util.stream.Stream<Path> walk = Files.walk(classes.toPath())) {
                walk.filter(p -> p.toString().endsWith(".class")).forEach(classFiles::add);
            }
            if (classFiles.isEmpty()) throw new IllegalArgumentException("no compiled classes");
            report(progress, 65, "Java 컴파일 완료 · " + classFiles.size() + "개 .class 생성");
            D8Command commandD8 = D8Command.builder()
                    .addProgramFiles(classFiles)
                    .addLibraryFiles(androidJar.toPath())
                    .setMinApiLevel(26)
                    .setOutput(dex.toPath(), OutputMode.DexIndexed)
                    .build();
            report(progress, 70, "D8 실행 · .class → classes.dex 변환");
            D8.run(commandD8);
            Path dexPath = new File(dex, "classes.dex").toPath();
            if(new File(dex,"classes2.dex").exists())
                throw new IllegalArgumentException("feature exceeds single DEX limit");
            byte[] dexBytes = Files.readAllBytes(dexPath);
            report(progress, 85, "DEX 생성 완료 · " + dexBytes.length + "바이트 · 메모리에 로드");
            InMemoryDexClassLoader loader = new InMemoryDexClassLoader(
                    ByteBuffer.wrap(dexBytes), FeatureModule.class.getClassLoader());
            Class<?> entry = loader.loadClass("kr.pe.teamzzazan.stock.RemoteFeature");
            Object instance = entry.getDeclaredConstructor().newInstance();
            if (!(instance instanceof FeatureModule))
                throw new IllegalArgumentException("invalid FeatureModule implementation");
            report(progress, 95, "기능 클래스 로드 완료 · 화면 생성 검사 대기");
            return (FeatureModule) instance;
        } finally {
            deleteTree(work);
        }
    }

    private static String hex(byte[] bytes) {
        StringBuilder result = new StringBuilder(bytes.length * 2);
        for(byte b:bytes) result.append(String.format(Locale.US, "%02x", b & 255));
        return result.toString();
    }

    private static void deleteTree(File path) {
        if (!path.exists()) return;
        File[] children = path.listFiles();
        if (children != null) for(File child:children) deleteTree(child);
        path.delete();
    }
}
