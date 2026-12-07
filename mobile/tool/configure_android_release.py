#!/usr/bin/env python3
"""Configura a assinatura de release no projeto Android gerado pelo flutter create.

Uso (na raiz do repositório):
    python3 mobile/tool/configure_android_release.py mobile/android/app

O que faz no build.gradle.kts (ou build.gradle) do módulo `app`:
  1. lê `android/key.properties` (se existir);
  2. cria o signingConfig "release" com a keystore de upload;
  3. faz o buildType release usar esse signingConfig. Sem key.properties,
     cai na chave de debug (builds de teste em fork/PR continuam funcionando).

Se o arquivo gerado pelo Flutter mudar de formato e o script não reconhecer,
ele FALHA com erro explícito, para nunca publicar com a chave errada sem querer.
"""
import re
import sys
from pathlib import Path

MARK = "// escala-inteligente: assinatura de release"


def fail(msg: str) -> None:
    print(f"::error::configure_android_release: {msg}", file=sys.stderr)
    sys.exit(1)


def _indent_of(text: str, pos: int) -> str:
    line_start = text.rfind("\n", 0, pos) + 1
    m = re.match(r"[ \t]*", text[line_start:])
    return m.group(0) if m else ""


def patch_kts(text: str) -> str:
    # Em Gradle Kotlin DSL, o identificador `java` pode ser resolvido como
    # extensão do projeto Gradle, e não como o package Java. Importe a classe
    # explicitamente no topo do script para evitar "Unresolved reference: util".
    if not re.search(r"^import\s+java\.util\.Properties\s*$", text, re.M):
        text = "import java.util.Properties\n\n" + text

    props = (
        f"{MARK}\n"
        "val keystoreProperties = Properties()\n"
        'val keystorePropertiesFile = rootProject.file("key.properties")\n'
        "if (keystorePropertiesFile.exists()) {\n"
        "    keystorePropertiesFile.inputStream().use { keystoreProperties.load(it) }\n"
        "}\n\n"
    )
    m = re.search(r"^android\s*\{", text, re.M)
    if not m:
        fail("bloco `android {` não encontrado no build.gradle.kts")
    text = text[: m.start()] + props + text[m.start():]

    m = re.search(r"^([ \t]*)buildTypes\s*\{", text, re.M)
    if not m:
        fail("bloco `buildTypes {` não encontrado no build.gradle.kts")
    i = m.group(1)
    signing = (
        f"{i}signingConfigs {{\n"
        f'{i}    create("release") {{\n'
        f'{i}        keyAlias = keystoreProperties["keyAlias"] as String?\n'
        f'{i}        keyPassword = keystoreProperties["keyPassword"] as String?\n'
        f'{i}        storeFile = keystoreProperties["storeFile"]?.let {{ file(it) }}\n'
        f'{i}        storePassword = keystoreProperties["storePassword"] as String?\n'
        f"{i}    }}\n"
        f"{i}}}\n\n"
    )
    text = text[: m.start()] + signing + text[m.start():]

    use_release = (
        "signingConfig = if (keystorePropertiesFile.exists()) "
        'signingConfigs.getByName("release") else signingConfigs.getByName("debug")'
    )
    debug_re = re.compile(
        r'signingConfig\s*=\s*signingConfigs\.(?:getByName\("debug"\)|debug)'
    )
    if debug_re.search(text):
        text = debug_re.sub(use_release, text, count=1)
    else:
        rel = re.search(
            r'buildTypes\s*\{\s*(?:getByName\("release"\)|release)\s*\{', text
        )
        if not rel:
            fail("bloco `release {` não encontrado dentro de buildTypes")
        ind = _indent_of(text, rel.end() - 1) + "    "
        text = text[: rel.end()] + f"\n{ind}{use_release}" + text[rel.end():]

    if 'create("release")' not in text or 'signingConfigs.getByName("release")' not in text:
        fail("a verificação final do build.gradle.kts falhou")
    return text


def patch_groovy(text: str) -> str:
    props = (
        f"{MARK}\n"
        "def keystoreProperties = new Properties()\n"
        "def keystorePropertiesFile = rootProject.file('key.properties')\n"
        "if (keystorePropertiesFile.exists()) {\n"
        "    keystoreProperties.load(new FileInputStream(keystorePropertiesFile))\n"
        "}\n\n"
    )
    m = re.search(r"^android\s*\{", text, re.M)
    if not m:
        fail("bloco `android {` não encontrado no build.gradle")
    text = text[: m.start()] + props + text[m.start():]

    m = re.search(r"^([ \t]*)buildTypes\s*\{", text, re.M)
    if not m:
        fail("bloco `buildTypes {` não encontrado no build.gradle")
    i = m.group(1)
    signing = (
        f"{i}signingConfigs {{\n"
        f"{i}    release {{\n"
        f"{i}        keyAlias keystoreProperties['keyAlias']\n"
        f"{i}        keyPassword keystoreProperties['keyPassword']\n"
        f"{i}        storeFile keystoreProperties['storeFile'] ? file(keystoreProperties['storeFile']) : null\n"
        f"{i}        storePassword keystoreProperties['storePassword']\n"
        f"{i}    }}\n"
        f"{i}}}\n\n"
    )
    text = text[: m.start()] + signing + text[m.start():]

    use_release = (
        "signingConfig keystorePropertiesFile.exists() "
        "? signingConfigs.release : signingConfigs.debug"
    )
    debug_re = re.compile(r"signingConfig\s+signingConfigs\.debug")
    if debug_re.search(text):
        text = debug_re.sub(use_release, text, count=1)
    else:
        rel = re.search(r"buildTypes\s*\{\s*release\s*\{", text)
        if not rel:
            fail("bloco `release {` não encontrado dentro de buildTypes")
        ind = _indent_of(text, rel.end() - 1) + "    "
        text = text[: rel.end()] + f"\n{ind}{use_release}" + text[rel.end():]

    if "signingConfigs.release" not in text or "signingConfigs {" not in text:
        fail("a verificação final do build.gradle falhou")
    return text


def main() -> None:
    if len(sys.argv) != 2:
        fail("uso: configure_android_release.py <pasta android/app>")
    app = Path(sys.argv[1])
    kts, groovy = app / "build.gradle.kts", app / "build.gradle"
    if kts.exists():
        path, patcher = kts, patch_kts
    elif groovy.exists():
        path, patcher = groovy, patch_groovy
    else:
        fail(f"nenhum build.gradle(.kts) em {app}")
    text = path.read_text(encoding="utf-8")
    if MARK in text:
        print(f"{path.name}: já configurado, nada a fazer.")
        return
    path.write_text(patcher(text), encoding="utf-8")
    print(f"{path.name}: assinatura de release configurada.")


if __name__ == "__main__":
    main()
