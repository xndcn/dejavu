import '../model_store.dart';

const _revision = '75c43b069aac4d136ba6bc1122f995fedcfd2781';
const _base = 'Xenova/bge-small-zh-v1.5';

/// bge-small-zh-v1.5 (BAAI, MIT), exported to ONNX with int8 weights.
const semanticModel = ModelBundle('bge-small-zh-v1.5', [
  ModelFile(
    name: semanticVocabularyFile,
    url: 'https://huggingface.co/$_base/resolve/$_revision/vocab.txt',
    mirror: 'https://modelscope.cn/models/$_base/resolve/master/vocab.txt',
    bytes: 109540,
    digest: '45bbac6b341c319adc98a532532882e91a9cefc0329aa57bac9ae761c27b291c',
  ),
  ModelFile(
    name: semanticWeightsFile,
    url:
        'https://huggingface.co/$_base/resolve/$_revision/onnx/model_quantized.onnx',
    mirror:
        'https://modelscope.cn/models/$_base/resolve/master/onnx/model_quantized.onnx',
    bytes: 24010842,
    digest: '15b717c382bcb518ba457b93ea6850ede7f4f1cd8937454aa06972366cd19bcc',
  ),
]);

const semanticVocabularyFile = 'vocab.txt';
const semanticWeightsFile = 'model.onnx';
const semanticDimensions = 512;

/// Vectors from different ids are not comparable. Bump when the weights,
/// tokenizer or pooling change.
const semanticModelId = 'bge-small-zh-v1.5-int8-1';
