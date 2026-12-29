#include <metal_stdlib>
using namespace metal;
struct Vertex {
    float4 position [[position]];
    float2 uv;
};
vertex Vertex screenVertex(uint index [[vertex_id]]) {
    float2 uv=float2((index<<1)&2,index&2);
    return {float4(uv*float2(2,-2)+float2(-1,1),0,1),uv};
}
fragment half4 screenFragment(Vertex v [[stage_in]],texture2d<half> pixels [[texture(0)]]) {
    constexpr sampler nearest(coord::normalized, address::clamp_to_edge, filter::nearest);
    constexpr sampler linear(coord::normalized, address::clamp_to_edge, filter::linear);
    return pixels.get_width()==320?pixels.sample(nearest,v.uv):pixels.sample(linear,v.uv);
}
