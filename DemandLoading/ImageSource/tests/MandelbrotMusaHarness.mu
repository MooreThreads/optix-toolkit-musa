// SPDX-License-Identifier: BSD-3-Clause
//
// Direct MCC/MUSA verification for the production ImageSource Mandelbrot
// launcher.  This intentionally bypasses OptiX and compares device output to
// an independent host implementation.

#include <OptiXToolkit/ImageSource/DeviceMandelbrotImageKernels.h>

#include <musa_runtime.h>

#include <algorithm>
#include <cmath>
#include <cstdlib>
#include <cstring>
#include <iomanip>
#include <iostream>
#include <vector>

namespace {

constexpr unsigned int kGuardPixels = 8;
constexpr float        kGuardValue   = 12345.25f;
constexpr float        kAbsTolerance = 2.0e-4f;
constexpr float        kRelTolerance = 2.0e-4f;

void checkMusa( musaError_t error, const char* expression )
{
    if( error != musaSuccess )
    {
        std::cerr << "MUSA failure in " << expression << ": " << musaGetErrorString( error ) << '\n';
        std::exit( 2 );
    }
}

#define MUSA_CHECK( expression ) checkMusa( ( expression ), #expression )

struct Case
{
    const char*   name;
    unsigned int  width;
    unsigned int  height;
    unsigned int  clipWidth;
    unsigned int  clipHeight;
    bool          allMipLevels;
    double        xmin;
    double        ymin;
    double        xmax;
    double        ymax;
    int           maxIterations;
    bool          continuousIterations;
    unsigned int  colorCount;
};

float4 cpuMandelbrotColor( double x, double y, const imageSource::MandelbrotParams& params )
{
    double zx = x;
    double zy = y;
    int    n  = 0;
    for( ; n < params.max_iterations; ++n )
    {
        if( zx * zx + zy * zy > 4.0 )
            break;
        const double nextX = x + zx * zx - zy * zy;
        const double nextY = y + zx * zy + zy * zx;
        zx                 = nextX;
        zy                 = nextY;
    }

    if( n == params.max_iterations )
        return float4{ 0.0f, 0.0f, 0.0f, 0.0f };

    const float zn = static_cast<float>( zx * zx + zy * zy );
    float       continuousN = static_cast<float>( n );
    if( params.continuous_iterations )
        continuousN += 1.0f - std::log2( 0.5f * std::log( zn ) );

    const float v = continuousN / static_cast<float>( params.max_iterations );
    float       f = v * static_cast<float>( params.num_colors - 1 );
    int         i = static_cast<unsigned int>( f );
    if( i > params.num_colors - 2 )
        i = params.num_colors - 2;
    f = std::sqrt( f - static_cast<float>( i ) );

    const float4 c0 = params.colors[i];
    const float4 c1 = params.colors[i + 1];
    return float4{ c0.x * ( 1.0f - f ) + c1.x * f, c0.y * ( 1.0f - f ) + c1.y * f,
                   c0.z * ( 1.0f - f ) + c1.z * f, c0.w * ( 1.0f - f ) + c1.w * f };
}

unsigned long long mipPixels( unsigned int width, unsigned int height )
{
    unsigned long long total = 0;
    for( ;; )
    {
        total += static_cast<unsigned long long>( width ) * height;
        if( width == 1 && height == 1 )
            break;
        width  = ( width == 1 ) ? 1 : width >> 1;
        height = ( height == 1 ) ? 1 : height >> 1;
    }
    return total;
}

std::vector<unsigned long long> mipOffsets( unsigned int width, unsigned int height )
{
    std::vector<unsigned long long> offsets;
    unsigned long long              offset = 0;
    for( ;; )
    {
        offsets.push_back( offset );
        offset += static_cast<unsigned long long>( width ) * height;
        if( width == 1 && height == 1 )
            break;
        width  = ( width == 1 ) ? 1 : width >> 1;
        height = ( height == 1 ) ? 1 : height >> 1;
    }
    return offsets;
}

imageSource::MandelbrotParams makeParams( const Case& test, float4* output )
{
    imageSource::MandelbrotParams params{};
    params.width                 = test.width;
    params.height                = test.height;
    params.clip_width            = test.clipWidth;
    params.clip_height           = test.clipHeight;
    params.all_mip_levels        = test.allMipLevels;
    params.xmin                  = test.xmin;
    params.ymin                  = test.ymin;
    params.xmax                  = test.xmax;
    params.ymax                  = test.ymax;
    params.max_iterations        = test.maxIterations;
    params.num_colors            = static_cast<int>( test.colorCount );
    params.continuous_iterations = test.continuousIterations;
    params.output_buffer         = output;

    const float4 palette[] = { { 1.0f, 1.0f, 1.0f, 0.0f }, { 0.0f, 0.0f, 1.0f, 0.0f },
                               { 0.0f, 0.5f, 0.0f, 0.0f }, { 1.0f, 0.0f, 0.0f, 0.0f },
                               { 1.0f, 1.0f, 0.0f, 0.0f }, { 0.25f, 0.75f, 1.0f, 0.0f } };
    for( int i = 0; i < params.num_colors; ++i )
        params.colors[i] = palette[i];
    return params;
}

float4 expectedPixel( const imageSource::MandelbrotParams& params, unsigned int i, unsigned int j,
                      unsigned int width, unsigned int height )
{
    if( !params.all_mip_levels && ( i >= params.clip_width || j >= params.clip_height ) )
        return float4{ 0.0f, 0.0f, 0.0f, 0.0f };

    const double dx = static_cast<double>( i + 0.5 ) / width;
    const double dy = static_cast<double>( j + 0.5 ) / height;
    const double x  = params.xmin * ( 1.0 - dx ) + params.xmax * dx;
    const double y  = params.ymin * ( 1.0 - dy ) + params.ymax * dy;
    return cpuMandelbrotColor( x, y, params );
}

bool closeEnough( float actual, float expected, float& error )
{
    error = std::fabs( actual - expected );
    return error <= kAbsTolerance + kRelTolerance * std::fabs( expected );
}

bool runCase( const Case& test )
{
    const unsigned long long outputPixels = test.allMipLevels ? mipPixels( test.width, test.height )
                                                               : static_cast<unsigned long long>( test.width ) * test.height;
    const unsigned long long allocationPixels = outputPixels + 2ULL * kGuardPixels;
    std::vector<float4>      initial( allocationPixels, float4{ kGuardValue, kGuardValue, kGuardValue, kGuardValue } );
    std::vector<float4>      actual( allocationPixels );

    float4* deviceOutput = nullptr;
    MUSA_CHECK( musaMalloc( reinterpret_cast<void**>( &deviceOutput ), allocationPixels * sizeof( float4 ) ) );
    MUSA_CHECK( musaMemcpy( deviceOutput, initial.data(), allocationPixels * sizeof( float4 ), musaMemcpyHostToDevice ) );

    imageSource::MandelbrotParams params = makeParams( test, deviceOutput + kGuardPixels );
    imageSource::launchReadMandelbrotImage( params, nullptr );
    MUSA_CHECK( musaGetLastError() );
    MUSA_CHECK( musaDeviceSynchronize() );
    MUSA_CHECK( musaMemcpy( actual.data(), deviceOutput, allocationPixels * sizeof( float4 ), musaMemcpyDeviceToHost ) );
    MUSA_CHECK( musaFree( deviceOutput ) );

    const auto offsets = test.allMipLevels ? mipOffsets( test.width, test.height ) : std::vector<unsigned long long>{ 0 };
    unsigned long long pixelIndex = kGuardPixels;
    unsigned long long mismatches = 0;
    unsigned long long components  = 0;
    float              maxError    = 0.0f;

    unsigned int levelWidth  = test.width;
    unsigned int levelHeight = test.height;
    for( ;; )
    {
        const unsigned int expectedWidth  = test.allMipLevels ? levelWidth : test.width;
        const unsigned int expectedHeight = test.allMipLevels ? levelHeight : test.height;
        for( unsigned int j = 0; j < expectedHeight; ++j )
        {
            for( unsigned int i = 0; i < expectedWidth; ++i, ++pixelIndex )
            {
                const float4 expected = expectedPixel( params, i, j, test.allMipLevels ? levelWidth : test.clipWidth,
                                                       test.allMipLevels ? levelHeight : test.clipHeight );
                const float4 observed = actual[pixelIndex];
                float        error    = 0.0f;
                bool         pixelBad = false;
                const float* a        = &observed.x;
                const float* e        = &expected.x;
                for( int component = 0; component < 4; ++component )
                {
                    if( !closeEnough( a[component], e[component], error ) )
                    {
                        pixelBad = true;
                        ++components;
                    }
                    maxError = std::max( maxError, error );
                }
                if( pixelBad )
                    ++mismatches;
            }
        }

        if( !test.allMipLevels || ( levelWidth == 1 && levelHeight == 1 ) )
            break;
        levelWidth  = ( levelWidth == 1 ) ? 1 : levelWidth >> 1;
        levelHeight = ( levelHeight == 1 ) ? 1 : levelHeight >> 1;
    }

    bool prefixGuardOk = true;
    bool suffixGuardOk = true;
    for( unsigned int i = 0; i < kGuardPixels; ++i )
    {
        prefixGuardOk = prefixGuardOk && std::memcmp( &actual[i], &initial[i], sizeof( float4 ) ) == 0;
        suffixGuardOk = suffixGuardOk
                        && std::memcmp( &actual[kGuardPixels + outputPixels + i],
                                        &initial[kGuardPixels + outputPixels + i], sizeof( float4 ) ) == 0;
    }

    std::cout << "CASE " << test.name << " pixels=" << outputPixels << " offsets=";
    for( size_t i = 0; i < offsets.size(); ++i )
        std::cout << ( i == 0 ? "" : "," ) << offsets[i];
    std::cout << " max_abs_error=" << std::scientific << std::setprecision( 8 ) << maxError
              << " mismatched_pixels=" << mismatches << " mismatched_components=" << components
              << " prefix_guard=" << ( prefixGuardOk ? "PASS" : "FAIL" )
              << " suffix_guard=" << ( suffixGuardOk ? "PASS" : "FAIL" ) << '\n';

    return mismatches == 0 && prefixGuardOk && suffixGuardOk && pixelIndex == kGuardPixels + outputPixels;
}

}  // namespace

int main()
{
    MUSA_CHECK( musaSetDevice( 0 ) );

    int deviceCount = 0;
    MUSA_CHECK( musaGetDeviceCount( &deviceCount ) );
    if( deviceCount < 1 )
    {
        std::cerr << "No MUSA device is visible\n";
        return 3;
    }

    musaDeviceProp properties{};
    MUSA_CHECK( musaGetDeviceProperties( &properties, 0 ) );
    int runtimeVersion = 0;
    int driverVersion  = 0;
    MUSA_CHECK( musaRuntimeGetVersion( &runtimeVersion ) );
    MUSA_CHECK( musaDriverGetVersion( &driverVersion ) );
    std::cout << "MUSA device_count=" << deviceCount << " device=0 name=" << properties.name
              << " compute=" << properties.major << "." << properties.minor << " runtime=" << runtimeVersion
              << " driver=" << driverVersion << " visible_devices="
              << ( std::getenv( "MTHREADS_VISIBLE_DEVICES" ) ? std::getenv( "MTHREADS_VISIBLE_DEVICES" ) : "<unset>" )
              << " abs_tol=" << kAbsTolerance << " rel_tol=" << kRelTolerance << '\n';

    const Case tests[] = {
        { "tail_67x35", 67, 35, 67, 35, false, -2.0, -1.25, 0.8, 1.5, 41, false, 5 },
        { "single_dim_1x9", 1, 9, 1, 9, false, -1.8, -1.1, 0.3, 1.4, 29, false, 5 },
        { "clipped_13x7_clip_9x5", 13, 7, 9, 5, false, -1.2, -0.8, 0.6, 0.75, 33, false, 5 },
        { "mips_7x5", 7, 5, 7, 5, true, -2.0, -1.5, 1.2, 1.0, 47, false, 5 },
        { "settings_11x9", 11, 9, 11, 9, false, -0.91, -0.35, -0.12, 0.18, 23, true, 6 },
    };

    bool allPassed = true;
    for( const Case& test : tests )
        allPassed = runCase( test ) && allPassed;

    std::cout << ( allPassed ? "MUSA_MANDELBROT_RESULT PASS\n" : "MUSA_MANDELBROT_RESULT FAIL\n" );
    return allPassed ? 0 : 1;
}
