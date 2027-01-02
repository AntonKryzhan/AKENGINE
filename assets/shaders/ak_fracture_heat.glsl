// Match ak_heat_curve and ak_cut_temp in the DLM material library.
float heatCurve(uint material,float kelvin) {
    float t=clamp(kelvin,298.,933.)*.001;
    if(material==6u) return (28.0892+t*(-5.414849+t*(8.560423+t*3.42737))-.277375/(t*t))/.026981539;
    if(material==13u) {
        t=clamp(kelvin,298.,1900.)*.001;
        return (23.95930+t*(2.63968+t*(1.25775-t*.254642))-.048407/(t*t))/.18384;
    }
    if(material==1u || material==14u || material==12u) {
        t=clamp(kelvin,298.,700.)*.001;
        return (18.42868+t*(24.64301+t*(-8.91372+t*9.664706))-.012643/(t*t))/.055845;
    }
    if(material==0u) {
        t=clamp(kelvin,298.,1358.)*.001;
        return (17.72891+t*(28.0987+t*(-31.25289+t*13.97243))+.068611/(t*t))/.063546;
    }
    return 1.;
}
float materialTemp(uint material,float specific,float soften,float latent,float energy) {
    float trial=min(soften,298.+energy/specific);
    float cp=specific*(heatCurve(material,(trial+298.)*.5)/heatCurve(material,298.));
    float sensible=(soften-298.)*cp;
    if(energy<=sensible) return 298.+energy/cp;
    return min(10000.,soften+max(0.,energy-sensible-latent)/cp);
}
