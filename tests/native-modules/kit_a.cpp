// cn-kit-a.dll: the native library of a fake kit that models shapes. Never published.
#define CN_KIT_BUILD
#include "kit.h"

#include <BRepFilletAPI_MakeFillet.hxx>
#include <BRepGProp.hxx>
#include <BRepPrimAPI_MakeBox.hxx>
#include <GProp_GProps.hxx>
#include <NCollection_IndexedMap.hxx>
#include <Standard_Version.hxx>
#include <Standard_VersionInfo.hxx>
#include <TopExp.hxx>
#include <TopTools_ShapeMapHasher.hxx>
#include <TopoDS.hxx>

#include <windows.h>

#include <atomic>
#include <exception>
#include <numbers>
#include <string>

namespace
{
thread_local std::string lastError;
std::atomic<int> liveShapes{0};

template <typename T, typename F> T Guard(T failure, F function)
{
    lastError.clear();
    try
    {
        return function();
    }
    catch (const std::exception& error) // Standard_Failure is a std::exception
    {
        lastError = error.what();
    }
    catch (...)
    {
        lastError = "unknown exception";
    }
    return failure;
}

double Volume(const TopoDS_Shape& shape)
{
    GProp_GProps properties;
    BRepGProp::VolumeProperties(shape, properties);
    return properties.Mass();
}
} // namespace

extern "C" {

const char* cn_kit_a_version(void) { return OCCT_Version_String_Complete(); }

const char* cn_kit_a_error(void) { return lastError.c_str(); }

double cn_kit_a_fillet_volume(double* expected)
{
    return Guard(-1.0, [&]
    {
        const double a = 10.0, b = 20.0, c = 30.0, r = 1.0;
        const TopoDS_Shape box = BRepPrimAPI_MakeBox(a, b, c).Shape();
        BRepFilletAPI_MakeFillet fillet(box);
        NCollection_IndexedMap<TopoDS_Shape, TopTools_ShapeMapHasher> edges;
        TopExp::MapShapes(box, TopAbs_EDGE, edges);
        for (int index = 1; index <= edges.Extent(); ++index) fillet.Add(r, TopoDS::Edge(edges(index)));
        const double x = a - 2 * r, y = b - 2 * r, z = c - 2 * r;
        if (expected != nullptr)
            *expected = x * y * z + 2 * r * (x * y + y * z + x * z) + std::numbers::pi * r * r * (x + y + z)
                        + 4.0 / 3.0 * std::numbers::pi * r * r * r;
        return Volume(fillet.Shape());
    });
}

void* cn_kit_a_make_box(double x, double y, double z)
{
    return Guard<void*>(nullptr, [&]
    {
        void* shape = new TopoDS_Shape(BRepPrimAPI_MakeBox(x, y, z).Shape());
        ++liveShapes;
        return shape;
    });
}

double cn_kit_a_volume(const void* shape)
{
    return Guard(-1.0, [&] { return Volume(*static_cast<const TopoDS_Shape*>(shape)); });
}

void cn_kit_a_free(void* shape)
{
    if (shape == nullptr) return;
    delete static_cast<TopoDS_Shape*>(shape);
    --liveShapes;
}

int cn_kit_a_live_shapes(void) { return liveShapes; }

void* cn_kit_a_tkernel(void) { return GetModuleHandleA("TKernel" CN_SUFFIX ".dll"); }
}
