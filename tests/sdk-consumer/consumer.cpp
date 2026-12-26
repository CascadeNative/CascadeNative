// cn-consumer.dll: uses the OCCT of the SDK like the native library of a kit.
// The checks and their reasons: docs/TEST-AND-ACCEPTANCE.md, section 2.5.
#include "consumer.h"

#include <Aspect_DisplayConnection.hxx>
#include <BRepAlgoAPI_Fuse.hxx>
#include <BRepFilletAPI_MakeFillet.hxx>
#include <BRepGProp.hxx>
#include <BRepMesh_IncrementalMesh.hxx>
#include <BRepPrimAPI_MakeBox.hxx>
#include <BRep_Tool.hxx>
#include <BinDrivers.hxx>
#include <Font_BRepFont.hxx>
#include <Font_BRepTextBuilder.hxx>
#include <Font_FontMgr.hxx>
#include <GProp_GProps.hxx>
#include <Message_ProgressIndicator.hxx>
#include <NCollection_IndexedDataMap.hxx>
#include <NCollection_IndexedMap.hxx>
#include <OpenGl_GraphicDriver.hxx>
#include <Poly_Triangulation.hxx>
#include <RWGltf_CafReader.hxx>
#include <RWGltf_CafWriter.hxx>
#include <Standard_Failure.hxx>
#include <Standard_Version.hxx>
#include <Standard_VersionInfo.hxx>
#include <TCollection_ExtendedString.hxx>
#include <TDataStd_Integer.hxx>
#include <TDataStd_Name.hxx>
#include <TDocStd_Application.hxx>
#include <TDocStd_Document.hxx>
#include <TopExp.hxx>
#include <TopLoc_Location.hxx>
#include <TopTools_ShapeMapHasher.hxx>
#include <TopoDS.hxx>
#include <XCAFDoc_DocumentTool.hxx>
#include <XCAFDoc_ShapeTool.hxx>
#include <gp_Pnt.hxx>

#include <cmath>
#include <exception>
#include <filesystem>
#include <fstream>
#include <numbers>
#include <stdexcept>
#include <string>

namespace
{
using ShapeMap = NCollection_IndexedMap<TopoDS_Shape, TopTools_ShapeMapHasher>;

// Each check returns its measured values as text, or throws.
void Require(bool condition, const std::string& message)
{
    if (!condition) throw std::runtime_error(message);
}

std::filesystem::path Utf8Path(const std::string& text) { return std::u8string(text.begin(), text.end()); }

// The different subshapes of one kind: an edge that two faces share counts once.
ShapeMap Subshapes(const TopoDS_Shape& shape, TopAbs_ShapeEnum kind)
{
    ShapeMap map;
    TopExp::MapShapes(shape, kind, map);
    return map;
}

std::string CompareVolume(const TopoDS_Shape& shape, double expected)
{
    GProp_GProps properties;
    BRepGProp::VolumeProperties(shape, properties);
    const std::string detail = "volume " + std::to_string(properties.Mass()) + ", expected " + std::to_string(expected);
    Require(std::abs(properties.Mass() - expected) < 1e-6 * expected, detail);
    return detail;
}

int CountTriangles(const TopoDS_Shape& shape)
{
    int count = 0;
    const ShapeMap faces = Subshapes(shape, TopAbs_FACE);
    for (int index = 1; index <= faces.Extent(); ++index)
    {
        TopLoc_Location location;
        const occ::handle<Poly_Triangulation> mesh = BRep_Tool::Triangulation(TopoDS::Face(faces(index)), location);
        if (!mesh.IsNull()) count += mesh->NbTriangles();
    }
    return count;
}

// The version that the DLL reports. The headers have their own copy: both must agree.
std::string CheckVersion(const std::string&)
{
    const std::string library = OCCT_Version_String_Complete();
    Require(library == OCC_VERSION_COMPLETE, "DLL " + library + ", headers " + OCC_VERSION_COMPLETE);
    return "DLL and headers " + library;
}

// A box with every edge rounded is a smaller box, six plates, twelve quarter cylinders and one ball.
std::string CheckFillet(const std::string&)
{
    const double a = 10.0, b = 20.0, c = 30.0, r = 1.0;
    const TopoDS_Shape box = BRepPrimAPI_MakeBox(a, b, c).Shape();
    BRepFilletAPI_MakeFillet fillet(box);
    const ShapeMap edges = Subshapes(box, TopAbs_EDGE);
    for (int index = 1; index <= edges.Extent(); ++index) fillet.Add(r, TopoDS::Edge(edges(index)));

    const double x = a - 2 * r, y = b - 2 * r, z = c - 2 * r;
    return CompareVolume(fillet.Shape(), x * y * z + 2 * r * (x * y + y * z + x * z)
                                             + std::numbers::pi * r * r * (x + y + z) + 4.0 / 3.0 * std::numbers::pi * r * r * r);
}

// FreeType reads the font that OCCT carries in TKService, so the result does not depend on the computer.
std::string CheckText(const std::string& folder)
{
    const occ::handle<NCollection_Buffer> data = Font_FontMgr::EmbedFallbackFont();
    Require(!data.IsNull() && data->Size() > 0, "no embedded font");
    const std::string path = folder + "/cn-consumer-font.woff";
    {
        std::ofstream file(Utf8Path(path), std::ios::binary);
        file.write(reinterpret_cast<const char*>(data->Data()), static_cast<std::streamsize>(data->Size()));
    }
    std::string detail;
    {
        Font_BRepFont font(path.c_str(), 10.0, 0);
        const TopoDS_Shape text = Font_BRepTextBuilder().Perform(font, "A8");
        // One face for each letter. "A" has one hole and "8" has two: five closed curves.
        detail = std::to_string(Subshapes(text, TopAbs_FACE).Extent()) + " faces, "
                 + std::to_string(Subshapes(text, TopAbs_WIRE).Extent()) + " wires";
    }
    std::filesystem::remove(Utf8Path(path));
    Require(detail == "2 faces, 5 wires", detail + ", expected 2 faces, 5 wires");
    return "\"A8\": " + detail;
}

// Writes and reads a binary glTF file (RapidJSON).
std::string CheckGltf(const std::string& folder)
{
    const TopoDS_Shape box = BRepPrimAPI_MakeBox(10.0, 20.0, 30.0).Shape();
    BRepMesh_IncrementalMesh(box, 0.1);
    const occ::handle<TDocStd_Document> document = new TDocStd_Document("BinXCAF");
    XCAFDoc_DocumentTool::ShapeTool(document->Main())->AddShape(box);

    const std::string path = folder + "/cn-consumer.glb";
    RWGltf_CafWriter writer(path.c_str(), true);
    Require(writer.Perform(document, NCollection_IndexedDataMap<TCollection_AsciiString, TCollection_AsciiString>(),
                           Message_ProgressRange()),
            "the glTF file was not written");

    RWGltf_CafReader reader;
    reader.SetDocument(new TDocStd_Document("BinXCAF"));
    const bool isRead = reader.Perform(TCollection_AsciiString(path.c_str()), Message_ProgressRange());
    std::filesystem::remove(Utf8Path(path));
    Require(isRead, "the glTF file was not read");
    const int triangles = CountTriangles(reader.SingleShape());
    Require(triangles == 12, std::to_string(triangles) + " triangles, expected 12");
    return "12 triangles written and read";
}

// OCCT refuses a box without volume. The exception crosses the border between two DLLs.
std::string CheckException(const std::string&)
{
    try
    {
        BRepPrimAPI_MakeBox(0.0, 0.0, 0.0).Shape();
    }
    catch (const Standard_Failure& failure)
    {
        return std::string("caught ") + failure.ExceptionType();
    }
    throw std::runtime_error("no exception for a box without volume");
}

// Writes and reads a binary OCAF document. The drivers are registered in the code, without a resource file.
std::string CheckOcaf(const std::string& folder)
{
    const TCollection_ExtendedString path((folder + "/cn-consumer.cbf").c_str(), true);
    const int number = 802;
    const TCollection_ExtendedString name("CascadeNative");
    {
        const occ::handle<TDocStd_Application> application = new TDocStd_Application();
        BinDrivers::DefineFormat(application);
        occ::handle<TDocStd_Document> document;
        application->NewDocument("BinOcaf", document);
        TDataStd_Integer::Set(document->Main().FindChild(1), number);
        TDataStd_Name::Set(document->Main().FindChild(2), name);
        const PCDM_StoreStatus status = application->SaveAs(document, path);
        application->Close(document);
        Require(status == PCDM_SS_OK, "not saved, status " + std::to_string(status));
    }
    const occ::handle<TDocStd_Application> application = new TDocStd_Application();
    BinDrivers::DefineFormat(application);
    occ::handle<TDocStd_Document> document;
    const PCDM_ReaderStatus status = application->Open(path, document);
    std::filesystem::remove(Utf8Path(folder + "/cn-consumer.cbf"));
    Require(status == PCDM_RS_OK, "not opened, status " + std::to_string(status));

    occ::handle<TDataStd_Integer> readNumber;
    occ::handle<TDataStd_Name> readName;
    const bool found = document->Main().FindChild(1).FindAttribute(TDataStd_Integer::GetID(), readNumber)
                       && document->Main().FindChild(2).FindAttribute(TDataStd_Name::GetID(), readName);
    const bool same = found && readNumber->Get() == number && readName->Get() == name;
    application->Close(document);
    Require(same, "the document has another content");
    return "an integer and a name written and read";
}

// TKOpenGl loads and creates its driver. Nothing is drawn and no window is opened.
std::string CheckOpenGl(const std::string&)
{
    const occ::handle<Graphic3d_GraphicDriver> driver = new OpenGl_GraphicDriver(new Aspect_DisplayConnection(), false);
    const std::string type = driver->DynamicType()->Name();
    Require(type == "OpenGl_GraphicDriver", "the driver is a " + type);
    return "driver created, nothing drawn";
}

// OCCT calls the virtual functions of a class that this DLL derives: the layout of the table is the same.
class CountingProgress : public Message_ProgressIndicator
{
public:
    int ShowCalls = 0;
    int BreakCalls = 0;

protected:
    void Show(const Message_ProgressScope&, const bool) override { ++ShowCalls; }
    bool UserBreak() override { ++BreakCalls; return false; }
};

std::string CheckVirtualCalls(const std::string&)
{
    const occ::handle<CountingProgress> progress = new CountingProgress();
    BRepAlgoAPI_Fuse fuse(BRepPrimAPI_MakeBox(10.0, 10.0, 10.0).Shape(),
                          BRepPrimAPI_MakeBox(gp_Pnt(5.0, 5.0, 5.0), 10.0, 10.0, 10.0).Shape(), progress->Start());
    const std::string volume = CompareVolume(fuse.Shape(), 1875.0);
    Require(progress->ShowCalls > 0 && progress->BreakCalls > 0, "OCCT did not call the derived class");
    return volume + ", " + std::to_string(progress->ShowCalls) + " and " + std::to_string(progress->BreakCalls) + " virtual calls";
}
} // namespace

extern "C" __declspec(dllexport) void cn_consumer_run(const char* folder, CnReport report, void* context)
{
    const auto check = [&](const char* name, std::string (*function)(const std::string&))
    {
        try
        {
            report(context, name, true, function(folder).c_str());
        }
        catch (const std::exception& error) // Standard_Failure is a std::exception
        {
            report(context, name, false, error.what());
        }
    };
    check("version", CheckVersion);
    check("fillet", CheckFillet);
    check("text", CheckText);
    check("gltf", CheckGltf);
    check("exception", CheckException);
    check("ocaf", CheckOcaf);
    check("opengl", CheckOpenGl);
    check("virtual", CheckVirtualCalls);
}
