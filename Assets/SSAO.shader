Shader "Hidden/SSAO/Template"
{
    SubShader
    {
        Tags { "RenderPipeline" = "UniversalPipeline" }

        Pass
        {
            Name "SSAO Template"
            ZTest Always
            ZWrite Off
            Cull Off

            HLSLPROGRAM
            #pragma vertex Vert
            #pragma fragment Frag

            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"
            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/DeclareDepthTexture.hlsl"
            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/DeclareNormalsTexture.hlsl"
            #include "Packages/com.unity.render-pipelines.core/ShaderLibrary/GlobalSamplers.hlsl"

            TEXTURE2D_X(_BlitTexture);

            CBUFFER_START(UnityPerMaterial)
                float _SSAO_Radius;
                float _SSAO_SampleCount;
                float _SSAO_Intensity;
                float _SSAO_DisplayMode;
            CBUFFER_END

            struct Attributes
            {
                uint vertexID : SV_VertexID;
            };

            struct Varyings
            {
                float4 positionCS : SV_POSITION;
                float2 uv : TEXCOORD0;
            };

            Varyings Vert(Attributes input)
            {
                Varyings output;
                output.positionCS = GetFullScreenTriangleVertexPosition(input.vertexID);
                output.uv = GetFullScreenTriangleTexCoord(input.vertexID);
                return output;
            }

            float3 ReconstructWorldPosition(float2 uv, float deviceDepth)
            {
                return ComputeWorldSpacePosition(uv, deviceDepth, UNITY_MATRIX_I_VP);
            }

            float EvaluateAO(float2 uv, float deviceDepth, float3 normalWS, float3 positionWS){

             const float PI2 = 6.2831853;
             const float GOLDEN_ANGLE = 2.39996323;

             float r = max(_SSAO_Radius, 0.01);
             int samples = clamp((int)_SSAO_SampleCount, 1, 64);

             float3 n = normalize(normalWS);

             float2 coord = floor(uv * _ScaledScreenParams.xy);
             float randomValue = frac(
                 sin(dot(coord, float2(12.9898, 78.233))) * 43758.5453);

             float rotation = randomValue * PI2;

             float3 randomAxis = float3( cos(rotation),sin(rotation), 0.0 );

             float3 tangent = randomAxis - n * dot(randomAxis, n);

             float3 alternativeAxis = (abs(n.y) < 0.99)
             ? float3(0.0, 1.0, 0.0)
             : float3(1.0, 0.0, 0.0);

             tangent = (dot(tangent, tangent) < 0.001)
             ? cross(alternativeAxis, n)
             : tangent;

             tangent = normalize(tangent);
             float3 bitangent = normalize(cross(n, tangent));

             float occlusion = 0.0;
             float weightTotal = 0.0;
 
             float baseDepth = LinearEyeDepth(deviceDepth, _ZBufferParams);
 
             for (int j = 0; j < 64; ++j)
             {
               if (j == samples)
               break;

             float ratio = (j + 0.5) / samples;
             float vertical = ratio;

             float horizontal = sqrt(saturate(1.0 - vertical * vertical));
             float azimuth = GOLDEN_ANGLE * j;

             float2 circle = float2(cos(azimuth),sin(azimuth)) * horizontal;

             float3 hemisphereVector = float3(  circle.x, circle.y, vertical);
             float3 direction = tangent * hemisphereVector.x + bitangent * hemisphereVector.y + n * hemisphereVector.z;

             direction = normalize(direction);

             float contributionWeight = saturate(dot(n, direction));

            float3 testPoint = positionWS + direction * r;
            float4 clipPoint = TransformWorldToHClip(testPoint);

            if (clipPoint.w <= 0.0001)
                continue;

            float4 projectedPoint = ComputeScreenPos(clipPoint);
            float2 projectedUV = projectedPoint.xy / projectedPoint.w;

            bool validUV = all(
                (projectedUV >= 0.0) && (projectedUV <= 1.0)
            );

            if (!validUV)
                continue;

            
            float sampledDepth = SampleSceneDepth(projectedUV);

            #if UNITY_REVERSED_Z
                bool isBackground = sampledDepth <= 0.00001;
            #else
                bool isBackground = sampledDepth >= 0.99999;
            #endif

            if (isBackground)
                continue;

            float linearDepth = LinearEyeDepth(
                sampledDepth,
                _ZBufferParams
            );

            float pointDepth = -TransformWorldToView(testPoint).z;

            float depthTest = linearDepth < pointDepth - 0.025
                ? 1.0
                : 0.0;

            float depthDistance = abs(baseDepth - linearDepth);

            float attenuation = saturate(
                r / max(depthDistance, 0.0001)
            );

            float sampleContribution =
                depthTest * contributionWeight * attenuation;

            occlusion = occlusion + sampleContribution;
            weightTotal = weightTotal + contributionWeight;
        }

        float result = (weightTotal > 0.0001)
            ? 1.0 - occlusion / weightTotal
            : 1.0;

        return saturate(result);
    }

         half4 Frag(Varyings input) : SV_Target
            {
                float4 source = SAMPLE_TEXTURE2D_X(_BlitTexture, sampler_LinearClamp, input.uv);
                float deviceDepth = SampleSceneDepth(input.uv);
                float3 normalWS = SampleSceneNormals(input.uv);
                float3 positionWS = ReconstructWorldPosition(input.uv, deviceDepth);
                float ao = EvaluateAO(input.uv, deviceDepth, normalWS, positionWS);

                if (_SSAO_DisplayMode > 0.5)
                    return half4(ao, ao, ao, 1.0);

                float effect = lerp(1.0, ao, saturate(_SSAO_Intensity));
                return half4(source.rgb * effect, source.a);
            }
            ENDHLSL
        }
    }
}
