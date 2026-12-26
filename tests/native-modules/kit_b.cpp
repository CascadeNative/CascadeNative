// cn-kit-b.dll: the native library of a second fake kit: text (FreeType), mesh and the OpenGL driver.
// It uses libraries that module A does not load. Never published.
#define CN_KIT_BUILD
#include "kit.h"

#include <Aspect_DisplayConnection.hxx>
#include <BRepMesh_IncrementalMesh.hxx>
#include <BRep_Tool.hxx>
#include <Font_BRepFont.hxx>
#include <Font_BRepTextBuilder.hxx>
#include <Font_FontMgr.hxx>
#include <NCollection_IndexedMap.hxx>
#include <OpenGl_GraphicDriver.hxx>
#include <Poly_Triangulation.hxx>
#include <Standard_Version.hxx>
#include <Standard_VersionInfo.hxx>
#include <TopExp.hxx>
#include <TopLoc_Location.hxx>
#include <TopTools_ShapeMapHasher.hxx>
#include <TopoDS.hxx>

#include <windows.h>

#include <exception>
#include <filesystem>
#include <fstream>
#include <stdexcept>
#include <string>

namespace
{
using ShapeMap = NCollection_IndexedMap<TopoDS_Shape, TopTools_ShapeMapHasher>;

thread_local std::string lastError;

template <typename T, typename F> T Guard(T failure, F function)
{
    lastError.clear();
    try
    {
        return function();
    }
    catch (const std::exception& error)
    {
        lastError = error.what();
    }
    catch (...)
    {
        lastError = "unknown exception";
    }
    return failure;
}

ShapeMap Subshapes(const TopoDS_Shape& shape, TopAbs_ShapeEnum kind)
{
    ShapeMap map;
    TopExp::MapShapes(shape, kind, map);
    return map;
}

std::filesystem::path Utf8Path(const std::string& text) { return std::u8string(text.begin(), text.end()); }
} // namespace

extern "C" {

const char* cn_kit_b_version(void) { return OCCT_Version_String_Complete(); }

const char* cn_kit_b_error(void) { return lastError.c_str(); }

int cn_kit_b_text(const char* folder, int* faces, int* wires)
{
    return Guard(0, [&]
    {
        // The font that OCCT carries in TKService: the result does not depend on the computer.
        const occ::handle<NCollection_Buffer> data = Font_FontMgr::EmbedFallbackFont();
        if (data.IsNull() || data->Size() == 0) throw std::runtime_error("no embedded font");
        const std::string path = std::string(folder) + "/cn-kit-b-font-" + std::to_string(GetCurrentProcessId()) + ".woff";
        {
            std::ofstream file(Utf8Path(path), std::ios::binary);
            file.write(reinterpret_cast<const char*>(data->Data()), static_cast<std::streamsize>(data->Size()));
        }
        {
            Font_BRepFont font(path.c_str(), 10.0, 0);
            const TopoDS_Shape text = Font_BRepTextBuilder().Perform(font, "A8");
            *faces = Subshapes(text, TopAbs_FACE).Extent();
            *wires = Subshapes(text, TopAbs_WIRE).Extent();
        }
        std::filesystem::remove(Utf8Path(path));
        return 1;
    });
}

int cn_kit_b_mesh_triangles(const void* shape)
{
    return Guard(-1, [&]
    {
        const TopoDS_Shape& source = *static_cast<const TopoDS_Shape*>(shape);
        BRepMesh_IncrementalMesh(source, 0.1);
        int count = 0;
        const ShapeMap faces = Subshapes(source, TopAbs_FACE);
        for (int index = 1; index <= faces.Extent(); ++index)
        {
            TopLoc_Location location;
            const occ::handle<Poly_Triangulation> mesh = BRep_Tool::Triangulation(TopoDS::Face(faces(index)), location);
            if (!mesh.IsNull()) count += mesh->NbTriangles();
        }
        return count;
    });
}

int cn_kit_b_opengl(void)
{
    return Guard(0, [&]
    {
        const occ::handle<Graphic3d_GraphicDriver> driver = new OpenGl_GraphicDriver(new Aspect_DisplayConnection(), false);
        return std::string(driver->DynamicType()->Name()) == "OpenGl_GraphicDriver" ? 1 : 0;
    });
}

void* cn_kit_b_tkernel(void) { return GetModuleHandleA("TKernel" CN_SUFFIX ".dll"); }
}
