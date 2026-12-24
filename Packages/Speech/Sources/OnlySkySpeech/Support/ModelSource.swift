import FluidAudio

/// Where the speech models are downloaded from: Hugging Face, each repository at one commit. Left alone, FluidAudio takes whatever `main`
/// holds that day, and the environment variables `REGISTRY_URL` and `MODEL_REGISTRY_URL` send it to another host.
///
/// It is about downloads only. A model already on disk is loaded from there, whichever commit it came from: to FluidAudio, one downloaded
/// before the commits were fixed is not the one asked for, and it would go to the network for it (`FluidParakeetEngine.load(folder:)`).
enum ModelSource {
    static let host = "https://huggingface.co"

    /// The commit of each repository, by FluidAudio's own name for it (`Repo.remotePath`).
    static let revisions = [
        "FluidInference/parakeet-tdt-0.6b-v3-coreml": "7dd20fe6b1797d35f5e3307e8b1732d9a178edfe",
        "FluidInference/silero-vad-coreml": "b419383c55c110e2c9271fa6ee0ea83d03c70d96",
        "FluidInference/campplus-coreml": "f316edbc70d9023a94aaf8965538aba4330dc28e",
        "FluidInference/kokoro-82m-coreml": "2a6fab11d9a58509115c37b56a82a1b3357893b9",
    ]

    /// Every closure that loads or downloads a model calls it first. FluidAudio keeps these in unguarded globals: set once per process, before
    /// anything reads them.
    static func pin() { pinned }

    private static let pinned: Void = {
        ModelRegistry.baseURL = host
        ModelRegistry.revisionOverrides = revisions
    }()
}
