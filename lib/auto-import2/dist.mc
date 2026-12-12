include "ext/dist-ext.mc"

let distSetSeed = setSeed
let distBernoulliSample = bernoulliSample
let distBernoulliLogPmf = bernoulliLogPmf
let distBetaSample = betaSample
let distBetaLogPdf = betaLogPdf
let distGaussianSample = gaussianSample
let distGaussianLogPdf = gaussianLogPdf
let distExponentialSample = exponentialSample
let distExponentialLogPdf = exponentialLogPdf
let distGammaSample = gammaSample
let distGammaLogPdf = gammaLogPdf
let distPoissonSample = poissonSample
let distPoissonLogPmf = poissonLogPmf
let distUniformSample = uniformContinuousSample
let distUniformLogPdf = uniformContinuousLogPdf
let distUniformDiscreteSample = uniformDiscreteSample
let distUniformDiscreteLogPdf = uniformDiscreteLogPdf
let distRandomReal = lam. uniformContinuousSample 0. 1.
