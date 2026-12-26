// functional.exe <report.json> <work folder> [--resources <folder> | --no-resources]
//
// The functions of OCCT that CascadeNative ships, run from the files of the packages: modelling, data
// exchange, OCAF and XCAF, units, text, visualization, and the resources of resources-<line>. Each check
// measures a result and compares it with a value computed without OCCT; a check that cannot fail proves
// nothing. The report says, for each check, passed or not and what was measured.
//
// Resources: OCCT finds them only through environment variables. Like a kit, this program sets them for its
// own process, before the first use of OCCT, to the folder resources-<line> beside the DLLs (or --resources),
// never for the user or the computer. With --no-resources it sets none: the checks "resource ..." must then
// fail, and every other check must still pass. docs/SUPPORTED-FEATURES.md, section "Resources".
#include <windows.h>   // first: some OCCT headers include it with parts of the API switched off

#include <AIS_InteractiveContext.hxx>
#include <AIS_Shape.hxx>
#include <Aspect_DisplayConnection.hxx>
#include <BRepAlgoAPI_Common.hxx>
#include <BRepAlgoAPI_Cut.hxx>
#include <BRepAlgoAPI_Fuse.hxx>
#include <BRepCheck_Analyzer.hxx>
#include <BRepFilletAPI_MakeChamfer.hxx>
#include <BRepFilletAPI_MakeFillet.hxx>
#include <BRepGProp.hxx>
#include <BRepMesh_IncrementalMesh.hxx>
#include <BRepOffsetAPI_MakeThickSolid.hxx>
#include <BRepPrimAPI_MakeBox.hxx>
#include <BRepPrimAPI_MakeCone.hxx>
#include <BRepPrimAPI_MakeCylinder.hxx>
#include <BRepPrimAPI_MakeSphere.hxx>
#include <BRepPrimAPI_MakeTorus.hxx>
#include <BRepTools.hxx>
#include <BRep_Builder.hxx>
#include <BRep_Tool.hxx>
#include <BinDrivers.hxx>
#include <Font_BRepFont.hxx>
#include <Font_BRepTextBuilder.hxx>
#include <Font_FontMgr.hxx>
#include <GProp_GProps.hxx>
#include <Graphic3d_Texture2D.hxx>
#include <HLRBRep_Algo.hxx>
#include <HLRBRep_HLRToShape.hxx>
#include <HLRAlgo_Projector.hxx>
#include <IGESControl_Reader.hxx>
#include <IGESControl_Writer.hxx>
#include <Image_AlienPixMap.hxx>
#include <Message.hxx>
#include <Message_Messenger.hxx>
#include <Message_PrinterOStream.hxx>
#include <NCollection_IndexedDataMap.hxx>
#include <NCollection_IndexedMap.hxx>
#include <OpenGl_GraphicDriver.hxx>
#include <OSD_Environment.hxx>
#include <Poly_Triangulation.hxx>
#include <Quantity_Color.hxx>
#include <RWGltf_CafReader.hxx>
#include <RWGltf_CafWriter.hxx>
#include <RWObj_CafReader.hxx>
#include <RWObj_CafWriter.hxx>
#include <RWPly_CafWriter.hxx>
#include <STEPCAFControl_Reader.hxx>
#include <STEPCAFControl_Writer.hxx>
#include <STEPControl_Reader.hxx>
#include <STEPControl_Writer.hxx>
#include <ShapeFix_Shape.hxx>
#include <Standard_Failure.hxx>
#include <Standard_Version.hxx>
#include <Standard_VersionInfo.hxx>
#include <StlAPI.hxx>
#include <TCollection_ExtendedString.hxx>
#include <TDataStd_Integer.hxx>
#include <TDataStd_Name.hxx>
#include <TDocStd_Application.hxx>
#include <TDocStd_Document.hxx>
#include <TopExp.hxx>
#include <TopLoc_Location.hxx>
#include <TopTools_ShapeMapHasher.hxx>
#include <TopoDS.hxx>
#include <UnitsAPI.hxx>
#include <V3d_View.hxx>
#include <V3d_Viewer.hxx>
#include <VrmlAPI_Writer.hxx>
#include <WNT_WClass.hxx>
#include <WNT_Window.hxx>
#include <XCAFApp_Application.hxx>
#include <XCAFDoc_ColorTool.hxx>
#include <XCAFDoc_DocumentTool.hxx>
#include <XCAFDoc_ShapeTool.hxx>
#include <XmlDrivers.hxx>
#include <gp_Ax2.hxx>
#include <gp_Pnt.hxx>
#include <gp_Trsf.hxx>

#if __has_include(<MeshVS_Mesh.hxx>)
  #include <MeshVS_DataSource.hxx>
  #include <MeshVS_Drawer.hxx>
  #include <MeshVS_DisplayModeFlags.hxx>
  #include <MeshVS_DrawerAttribute.hxx>
  #include <MeshVS_Mesh.hxx>
  #include <MeshVS_MeshPrsBuilder.hxx>
  #include <TColStd_PackedMapOfInteger.hxx>
  #define CN_HAVE_MESHVS 1
#endif
#if __has_include(<D3DHost_GraphicDriver.hxx>)
  #include <D3DHost_GraphicDriver.hxx>
  #define CN_HAVE_D3DHOST 1
#endif

#include <chrono>
#include <cmath>
#include <cstdlib>
#include <filesystem>
#include <fstream>
#include <functional>
#include <iostream>
#include <numbers>
#include <sstream>
#include <stdexcept>
#include <string>
#include <thread>
#include <vector>

namespace
{
namespace fs = std::filesystem;
using ShapeMap = NCollection_IndexedMap<TopoDS_Shape, TopTools_ShapeMapHasher>;

std::string Work;       // the work folder, UTF-8
fs::path ResourceRoot;  // empty with --no-resources

void Require(bool condition, const std::string& message)
{
    if (!condition) throw std::runtime_error(message);
}

std::string Number(double value)
{
    std::ostringstream text;
    text.precision(10);
    text << value;
    return text.str();
}

std::string File(const std::string& name) { return Work + "/" + name; }

ShapeMap Subshapes(const TopoDS_Shape& shape, TopAbs_ShapeEnum kind)
{
    ShapeMap map;
    TopExp::MapShapes(shape, kind, map);
    return map;
}

double Volume(const TopoDS_Shape& shape)
{
    GProp_GProps properties;
    BRepGProp::VolumeProperties(shape, properties);
    return properties.Mass();
}

double Area(const TopoDS_Shape& shape)
{
    GProp_GProps properties;
    BRepGProp::SurfaceProperties(shape, properties);
    return properties.Mass();
}

std::string Near(const std::string& what, double found, double expected, double relative = 1e-6)
{
    const std::string detail = what + " " + Number(found) + ", expected " + Number(expected);
    Require(std::abs(found - expected) <= relative * std::abs(expected), detail);
    return detail;
}

int Triangles(const TopoDS_Shape& shape)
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

TopoDS_Shape Box(double a = 10.0, double b = 20.0, double c = 30.0) { return BRepPrimAPI_MakeBox(a, b, c).Shape(); }

std::string ReadText(const std::string& path)
{
    std::ifstream file(fs::u8path(path), std::ios::binary);
    std::stringstream text;
    text << file.rdbuf();
    return text.str();
}

// ---- Modelling -------------------------------------------------------------------------------------

std::string CheckVersion()
{
    const std::string library = OCCT_Version_String_Complete();
    Require(library == OCC_VERSION_COMPLETE, "DLL " + library + ", headers " + OCC_VERSION_COMPLETE);
    return "DLL and headers " + library;
}

std::string CheckPrimitives()
{
    const double pi = std::numbers::pi, r = 2.0, h = 5.0, R = 6.0;
    std::string detail;
    detail += Near("box", Volume(Box()), 6000.0) + "; ";
    detail += Near("cylinder", Volume(BRepPrimAPI_MakeCylinder(r, h).Shape()), pi * r * r * h) + "; ";
    detail += Near("sphere", Volume(BRepPrimAPI_MakeSphere(r).Shape()), 4.0 / 3.0 * pi * r * r * r) + "; ";
    detail += Near("cone", Volume(BRepPrimAPI_MakeCone(r, 0.0, h).Shape()), pi * r * r * h / 3.0) + "; ";
    detail += Near("torus", Volume(BRepPrimAPI_MakeTorus(R, r).Shape()), 2.0 * pi * pi * R * r * r);
    return detail;
}

std::string CheckTopology()
{
    const TopoDS_Shape box = Box();
    const int faces = Subshapes(box, TopAbs_FACE).Extent(), edges = Subshapes(box, TopAbs_EDGE).Extent(),
              vertices = Subshapes(box, TopAbs_VERTEX).Extent();
    Require(faces == 6 && edges == 12 && vertices == 8, "box: " + std::to_string(faces) + " faces, " + std::to_string(edges) + " edges, "
                                                            + std::to_string(vertices) + " vertices");
    Require(BRepCheck_Analyzer(box).IsValid(), "the box is not valid");
    return "box: 6 faces, 12 edges, 8 vertices, valid; " + Near("area", Area(box), 2.0 * (200.0 + 600.0 + 300.0));
}

std::string CheckBooleans()
{
    const TopoDS_Shape a = Box(10, 10, 10), b = BRepPrimAPI_MakeBox(gp_Pnt(5, 5, 5), 10, 10, 10).Shape();
    const double fuse = Volume(BRepAlgoAPI_Fuse(a, b).Shape()), common = Volume(BRepAlgoAPI_Common(a, b).Shape()),
                 cut = Volume(BRepAlgoAPI_Cut(a, b).Shape());
    return Near("fuse", fuse, 1875.0) + "; " + Near("common", common, 125.0) + "; " + Near("cut", cut, 875.0);
}

std::string CheckFillet()
{
    // A box with every edge rounded is a smaller box, six plates, twelve quarter cylinders and one ball.
    const double a = 10.0, b = 20.0, c = 30.0, r = 1.0, pi = std::numbers::pi;
    const TopoDS_Shape box = Box(a, b, c);
    BRepFilletAPI_MakeFillet fillet(box);
    const ShapeMap edges = Subshapes(box, TopAbs_EDGE);
    for (int index = 1; index <= edges.Extent(); ++index) fillet.Add(r, TopoDS::Edge(edges(index)));
    const double x = a - 2 * r, y = b - 2 * r, z = c - 2 * r;
    return Near("rounded box", Volume(fillet.Shape()), x * y * z + 2 * r * (x * y + y * z + x * z) + pi * r * r * (x + y + z) + 4.0 / 3.0 * pi * r * r * r);
}

// A chamfer of distance d on the 12 edges: the removed volume lies between the 12 edge prisms without the
// corners, d^2/2 * 4 * (a + b + c - 6d), and the 12 prisms of full length, d^2/2 * 4 * (a + b + c).
std::string CheckChamfer()
{
    const double a = 10.0, b = 20.0, c = 30.0, d = 1.0;
    const TopoDS_Shape box = Box(a, b, c);
    BRepFilletAPI_MakeChamfer chamfer(box);
    const ShapeMap edges = Subshapes(box, TopAbs_EDGE);
    for (int index = 1; index <= edges.Extent(); ++index) chamfer.Add(d, TopoDS::Edge(edges(index)));
    const TopoDS_Shape result = chamfer.Shape();
    Require(BRepCheck_Analyzer(result).IsValid(), "the chamfered box is not valid");
    const int faces = Subshapes(result, TopAbs_FACE).Extent();
    Require(faces == 26, std::to_string(faces) + " faces, expected 6 + 12 + 8 = 26");
    const double removed = a * b * c - Volume(result), low = 2 * d * d * (a + b + c - 6 * d), high = 2 * d * d * (a + b + c);
    Require(removed > low && removed < high, "removed volume " + Number(removed) + ", expected between " + Number(low) + " and " + Number(high));
    return "valid, 26 faces; removed volume " + Number(removed) + " between " + Number(low) + " and " + Number(high);
}

std::string CheckOffset()
{
    // A hollow box: the box minus the box shrunk by the thickness on the 5 faces that stay closed.
    const double a = 10.0, b = 20.0, c = 30.0, t = 1.0;
    const TopoDS_Shape box = Box(a, b, c);
    const ShapeMap faces = Subshapes(box, TopAbs_FACE);
    NCollection_List<TopoDS_Shape> open;
    // The top face: the face with the largest Z of its centre.
    TopoDS_Shape top;
    double topZ = -1e100;
    for (int index = 1; index <= faces.Extent(); ++index)
    {
        GProp_GProps properties;
        BRepGProp::SurfaceProperties(faces(index), properties);
        if (properties.CentreOfMass().Z() > topZ) { topZ = properties.CentreOfMass().Z(); top = faces(index); }
    }
    open.Append(top);
    BRepOffsetAPI_MakeThickSolid thick;
    thick.MakeThickSolidByJoin(box, open, -t, 1e-6);
    Require(thick.IsDone(), "MakeThickSolid failed");
    return Near("hollow box", Volume(thick.Shape()), a * b * c - (a - 2 * t) * (b - 2 * t) * (c - t));
}

std::string CheckHiddenLines()
{
    occ::handle<HLRBRep_Algo> algo = new HLRBRep_Algo();
    algo->Add(Box());
    algo->Projector(HLRAlgo_Projector(gp_Ax2(gp_Pnt(0, 0, 0), gp_Dir(1, 1, 1))));
    algo->Update();
    algo->Hide();
    HLRBRep_HLRToShape result(algo);
    const int visible = Subshapes(result.VCompound(), TopAbs_EDGE).Extent(), hidden = Subshapes(result.HCompound(), TopAbs_EDGE).Extent();
    // Seen along (1,1,1): 9 visible sharp edges and 3 hidden ones.
    Require(visible == 9 && hidden == 3, std::to_string(visible) + " visible and " + std::to_string(hidden) + " hidden edges, expected 9 and 3");
    return "9 visible and 3 hidden edges";
}

std::string CheckHealing()
{
    ShapeFix_Shape fix(Box());
    fix.Perform();
    Require(BRepCheck_Analyzer(fix.Shape()).IsValid(), "not valid after ShapeFix");
    return Near("box after ShapeFix", Volume(fix.Shape()), 6000.0);
}

// The parallel mesher of OCCT (its own thread pool, no TBB): the same triangles as the sequential one.
std::string CheckMesh()
{
    const TopoDS_Shape sequential = BRepPrimAPI_MakeSphere(10.0).Shape(), parallel = BRepPrimAPI_MakeSphere(10.0).Shape();
    BRepMesh_IncrementalMesh(sequential, 0.01, false, 0.1, false);
    BRepMesh_IncrementalMesh(parallel, 0.01, false, 0.1, true);
    const int a = Triangles(sequential), b = Triangles(parallel);
    Require(a > 1000 && a == b, "sequential " + std::to_string(a) + " triangles, parallel " + std::to_string(b));
    return std::to_string(a) + " triangles, sequential and parallel; " + std::to_string(std::thread::hardware_concurrency()) + " hardware threads";
}

// ---- Data exchange ---------------------------------------------------------------------------------

std::string CheckBrep()
{
    const std::string path = File("box.brep");
    Require(BRepTools::Write(Box(), path.c_str()), "not written");
    TopoDS_Shape read;
    Require(BRepTools::Read(read, path.c_str(), BRep_Builder()), "not read");
    return Near("volume read", Volume(read), 6000.0);
}

std::string CheckStep()
{
    const std::string path = File("box.step");
    STEPControl_Writer writer;
    Require(writer.Transfer(Box(), STEPControl_AsIs) == IFSelect_RetDone && writer.Write(path.c_str()) == IFSelect_RetDone, "not written");
    STEPControl_Reader reader;
    Require(reader.ReadFile(path.c_str()) == IFSelect_RetDone && reader.TransferRoots() > 0, "not read");
    return Near("volume read", Volume(reader.OneShape()), 6000.0);
}

std::string CheckIges()
{
    const std::string path = File("box.igs");
    IGESControl_Writer writer("MM", 1);
    Require(writer.AddShape(Box()) && writer.Write(path.c_str()), "not written");
    IGESControl_Reader reader;
    Require(reader.ReadFile(path.c_str()) == IFSelect_RetDone && reader.TransferRoots() > 0, "not read");
    const TopoDS_Shape shape = reader.OneShape();
    return std::to_string(Subshapes(shape, TopAbs_FACE).Extent()) + " faces read; " + Near("area read", Area(shape), 2200.0, 1e-4);
}

std::string CheckStl()
{
    const TopoDS_Shape box = Box();
    BRepMesh_IncrementalMesh(box, 0.1);
    const std::string path = File("box.stl");
    Require(StlAPI::Write(box, path.c_str(), true), "not written");
    TopoDS_Shape read;
    Require(StlAPI::Read(read, path.c_str()), "not read");
    const int faces = Subshapes(read, TopAbs_FACE).Extent();
    Require(faces == 12, std::to_string(faces) + " triangles read, expected 12");
    return "12 triangles written and read";
}

occ::handle<TDocStd_Document> MeshedDocument()
{
    const TopoDS_Shape box = Box();
    BRepMesh_IncrementalMesh(box, 0.1);
    const occ::handle<TDocStd_Document> document = new TDocStd_Document("BinXCAF");
    XCAFDoc_DocumentTool::ShapeTool(document->Main())->AddShape(box);
    return document;
}

std::string CheckObj()
{
    const std::string path = File("box.obj");
    RWObj_CafWriter writer(path.c_str());
    Require(writer.Perform(MeshedDocument(), NCollection_IndexedDataMap<TCollection_AsciiString, TCollection_AsciiString>(), Message_ProgressRange()),
            "not written");
    RWObj_CafReader reader;
    reader.SetDocument(new TDocStd_Document("BinXCAF"));
    Require(reader.Perform(TCollection_AsciiString(path.c_str()), Message_ProgressRange()), "not read");
    const int triangles = Triangles(reader.SingleShape());
    Require(triangles == 12, std::to_string(triangles) + " triangles read, expected 12");
    return "12 triangles written and read";
}

std::string WriteAndReadGltf(const std::string& name, bool draco)
{
    const std::string path = File(name);
    RWGltf_CafWriter writer(path.c_str(), true);
    if (draco)
    {
        RWGltf_DracoParameters parameters;
        parameters.DracoCompression = true;
        writer.SetCompressionParameters(parameters);
    }
    Require(writer.Perform(MeshedDocument(), NCollection_IndexedDataMap<TCollection_AsciiString, TCollection_AsciiString>(), Message_ProgressRange()),
            "not written");
    RWGltf_CafReader reader;
    reader.SetDocument(new TDocStd_Document("BinXCAF"));
    Require(reader.Perform(TCollection_AsciiString(path.c_str()), Message_ProgressRange()), "not read");
    const int triangles = Triangles(reader.SingleShape());
    const bool compressed = ReadText(path).find("KHR_draco_mesh_compression") != std::string::npos;
    Require(compressed == draco, std::string("KHR_draco_mesh_compression ") + (compressed ? "in" : "not in") + " the file");
    Require(triangles == 12, std::to_string(triangles) + " triangles read, expected 12");
    return std::string("12 triangles written and read") + (draco ? ", compressed with Draco (KHR_draco_mesh_compression), " : ", ")
           + std::to_string(fs::file_size(fs::u8path(path))) + " bytes";
}

std::string CheckGltf() { return WriteAndReadGltf("box.glb", false); }
std::string CheckGltfDraco() { return WriteAndReadGltf("box-draco.glb", true); }

std::string CheckPly()
{
    const std::string path = File("box.ply");
    RWPly_CafWriter writer(path.c_str());
    Require(writer.Perform(MeshedDocument(), NCollection_IndexedDataMap<TCollection_AsciiString, TCollection_AsciiString>(), Message_ProgressRange()),
            "not written");
    const std::string text = ReadText(path);
    Require(text.rfind("ply", 0) == 0 && text.find("element face 12") != std::string::npos, "the PLY file has no 12 faces");
    return "12 faces written";
}

std::string CheckVrml()
{
    const std::string path = File("box.wrl");
    Require(VrmlAPI_Writer().Write(Box(), path.c_str()), "not written");
    const std::string text = ReadText(path);
    Require(text.rfind("#VRML", 0) == 0, "not a VRML file");
    return std::to_string(text.size()) + " bytes of VRML";
}

// ---- OCAF and XCAF ---------------------------------------------------------------------------------

std::string SaveAndOpen(const occ::handle<TDocStd_Application>& application, const char* format, const std::string& name)
{
    const TCollection_ExtendedString path(File(name).c_str(), true);
    {
        occ::handle<TDocStd_Document> document;
        application->NewDocument(format, document);
        TDataStd_Integer::Set(document->Main().FindChild(1), 802);
        TDataStd_Name::Set(document->Main().FindChild(2), "CascadeNative");
        const PCDM_StoreStatus status = application->SaveAs(document, path);
        application->Close(document);
        Require(status == PCDM_SS_OK, std::string(format) + " not saved, status " + std::to_string(status));
    }
    occ::handle<TDocStd_Document> document;
    const PCDM_ReaderStatus status = application->Open(path, document);
    Require(status == PCDM_RS_OK, std::string(format) + " not opened, status " + std::to_string(status));
    occ::handle<TDataStd_Integer> number;
    const bool same = document->Main().FindChild(1).FindAttribute(TDataStd_Integer::GetID(), number) && number->Get() == 802;
    application->Close(document);
    Require(same, std::string(format) + ": another content");
    return std::string(format) + " saved and opened";
}

std::string CheckOcaf()
{
    const occ::handle<TDocStd_Application> application = new TDocStd_Application();
    BinDrivers::DefineFormat(application);
    XmlDrivers::DefineFormat(application);
    return SaveAndOpen(application, "BinOcaf", "doc.cbf") + "; " + SaveAndOpen(application, "XmlOcaf", "doc.xml");
}

// An assembly of two instances of one red, named part, through STEP AP214 with colours and names.
std::string CheckXcaf()
{
    const occ::handle<XCAFApp_Application> application = XCAFApp_Application::GetApplication();
    occ::handle<TDocStd_Document> document;
    application->NewDocument("BinXCAF", document);
    const occ::handle<XCAFDoc_ShapeTool> shapes = XCAFDoc_DocumentTool::ShapeTool(document->Main());
    const occ::handle<XCAFDoc_ColorTool> colors = XCAFDoc_DocumentTool::ColorTool(document->Main());
    const TDF_Label part = shapes->AddShape(Box(), false);
    TDataStd_Name::Set(part, "cn-part");
    colors->SetColor(part, Quantity_Color(1.0, 0.0, 0.0, Quantity_TOC_RGB), XCAFDoc_ColorGen);
    const TDF_Label assembly = shapes->NewShape();
    TDataStd_Name::Set(assembly, "cn-assembly");
    gp_Trsf move;
    move.SetTranslation(gp_Vec(100, 0, 0));
    shapes->AddComponent(assembly, part, TopLoc_Location());
    shapes->AddComponent(assembly, part, TopLoc_Location(move));
    shapes->UpdateAssemblies();

    const std::string path = File("assembly.step");
    STEPCAFControl_Writer writer;
    writer.SetColorMode(true);
    writer.SetNameMode(true);
    Require(writer.Transfer(document, STEPControl_AsIs) && writer.Write(path.c_str()) == IFSelect_RetDone, "not written");
    application->Close(document);

    occ::handle<TDocStd_Document> read;
    application->NewDocument("BinXCAF", read);
    STEPCAFControl_Reader reader;
    reader.SetColorMode(true);
    reader.SetNameMode(true);
    Require(reader.ReadFile(path.c_str()) == IFSelect_RetDone && reader.Transfer(read), "not read");
    const occ::handle<XCAFDoc_ShapeTool> readShapes = XCAFDoc_DocumentTool::ShapeTool(read->Main());
    NCollection_Sequence<TDF_Label> roots, components;
    readShapes->GetFreeShapes(roots);
    Require(roots.Length() == 1 && XCAFDoc_ShapeTool::IsAssembly(roots(1)), std::to_string(roots.Length()) + " free shapes, expected one assembly");
    XCAFDoc_ShapeTool::GetComponents(roots(1), components);
    Require(components.Length() == 2, std::to_string(components.Length()) + " components, expected 2");
    TDF_Label referred;
    XCAFDoc_ShapeTool::GetReferredShape(components(1), referred);
    occ::handle<TDataStd_Name> name, rootName;
    Require(referred.FindAttribute(TDataStd_Name::GetID(), name) && TCollection_AsciiString(name->Get()) == "cn-part", "the part has lost its name");
    Require(roots(1).FindAttribute(TDataStd_Name::GetID(), rootName) && TCollection_AsciiString(rootName->Get()) == "cn-assembly", "the assembly has lost its name");
    Quantity_Color color;
    const occ::handle<XCAFDoc_ColorTool> readColors = XCAFDoc_DocumentTool::ColorTool(read->Main());
    Require(readColors->GetColor(referred, XCAFDoc_ColorGen, color) || readColors->GetColor(readShapes->GetShape(referred), XCAFDoc_ColorSurf, color),
            "the part has lost its colour");
    Require(color.Red() > 0.99 && color.Green() < 0.01 && color.Blue() < 0.01, "the colour is not red");
    application->Close(read);
    return "an assembly of 2 instances, names and a red colour written to STEP and read back";
}

// ---- Units, text, messages --------------------------------------------------------------------------

std::string CheckUnits()
{
    // The table of units is inside TKernel (Units.dat compiled in): no resource needed.
    return Near("1 inch in mm", UnitsAPI::AnyToAny(1.0, "in", "mm"), 25.4) + "; " + Near("1 km in m", UnitsAPI::AnyToSI(1.0, "km"), 1000.0);
}

std::string CheckText()
{
    const occ::handle<NCollection_Buffer> data = Font_FontMgr::EmbedFallbackFont();
    Require(!data.IsNull() && data->Size() > 0, "no embedded font");
    const std::string path = File("font.woff");
    {
        std::ofstream file(fs::u8path(path), std::ios::binary);
        file.write(reinterpret_cast<const char*>(data->Data()), static_cast<std::streamsize>(data->Size()));
    }
    Font_BRepFont font(path.c_str(), 10.0, 0);
    const TopoDS_Shape text = Font_BRepTextBuilder().Perform(font, "A8");
    const int faces = Subshapes(text, TopAbs_FACE).Extent(), wires = Subshapes(text, TopAbs_WIRE).Extent();
    Require(faces == 2 && wires == 5, std::to_string(faces) + " faces, " + std::to_string(wires) + " wires, expected 2 and 5");
    return "\"A8\" with FreeType: 2 faces, 5 wires";
}

// ---- Visualization ---------------------------------------------------------------------------------

// A hidden window: never shown, so no test opens a window on the screen.
occ::handle<WNT_Window> HiddenWindow(int width, int height)
{
    static occ::handle<WNT_WClass> windowClass = new WNT_WClass("CascadeNativeFunctional", nullptr, CS_OWNDC);
    occ::handle<WNT_Window> window = new WNT_Window("CascadeNative test", windowClass, WS_POPUP, 0, 0, width, height, Quantity_NOC_BLACK);
    window->SetVirtual(true);
    return window;
}

struct Scene
{
    occ::handle<OpenGl_GraphicDriver> Driver;
    occ::handle<V3d_Viewer> Viewer;
    occ::handle<V3d_View> View;
    occ::handle<AIS_InteractiveContext> Context;
};

Scene NewScene(int width, int height)
{
    Scene scene;
    scene.Driver = new OpenGl_GraphicDriver(new Aspect_DisplayConnection(), false);
    scene.Viewer = new V3d_Viewer(scene.Driver);
    scene.Viewer->SetDefaultLights();
    scene.Viewer->SetLightOn();
    scene.View = scene.Viewer->CreateView();
    scene.View->SetWindow(HiddenWindow(width, height));
    scene.View->SetBackgroundColor(Quantity_NOC_BLACK);
    scene.Context = new AIS_InteractiveContext(scene.Viewer);
    return scene;
}

// The pixels of the view that are not the black background.
int PaintedPixels(const Scene& scene, int width, int height)
{
    Image_AlienPixMap image;
    V3d_ImageDumpOptions options;
    options.Width = width;
    options.Height = height;
    options.BufferType = Graphic3d_BT_RGB;
    Require(scene.View->ToPixMap(image, options), "the view was not rendered into an image");
    int painted = 0;
    for (int y = 0; y < height; ++y)
        for (int x = 0; x < width; ++x)
        {
            const Quantity_ColorRGBA pixel = image.PixelColor(x, y);
            if (pixel.GetRGB().Red() + pixel.GetRGB().Green() + pixel.GetRGB().Blue() > 0.05) ++painted;
        }
    return painted;
}

std::string CheckRendering()
{
    const int width = 200, height = 150;
    Scene scene = NewScene(width, height);
    const occ::handle<AIS_Shape> shape = new AIS_Shape(Box());
    scene.Context->Display(shape, AIS_Shaded, 0, false);
    scene.View->FitAll(0.1, false);
    const int painted = PaintedPixels(scene, width, height);
    const std::string renderer = scene.Driver->GetSharedContext().IsNull() ? "?" : scene.Driver->GetSharedContext()->Vendor().ToCString();
    Require(painted > width * height / 20, std::to_string(painted) + " painted pixels of " + std::to_string(width * height));
    return std::to_string(painted) + " of " + std::to_string(width * height) + " pixels painted by a shaded box in a hidden window, OpenGL vendor " + renderer;
}

#ifdef CN_HAVE_MESHVS
// One triangle: the smallest mesh that MeshVS can draw.
class TriangleSource : public MeshVS_DataSource
{
public:
    TriangleSource()
    {
        for (int node = 1; node <= 3; ++node) myNodes.Add(node);
        myElements.Add(1);
    }
    bool GetGeom(const int ID, const bool IsElement, NCollection_Array1<double>& Coords, int& NbNodes, MeshVS_EntityType& Type) const override
    {
        static const double points[3][3] = {{0, 0, 0}, {10, 0, 0}, {0, 10, 0}};
        if (IsElement)
        {
            if (ID != 1) return false;
            for (int node = 0; node < 3; ++node)
                for (int axis = 0; axis < 3; ++axis) Coords(Coords.Lower() + 3 * node + axis) = points[node][axis];
            NbNodes = 3;
            Type = MeshVS_ET_Face;
            return true;
        }
        if (ID < 1 || ID > 3) return false;
        for (int axis = 0; axis < 3; ++axis) Coords(Coords.Lower() + axis) = points[ID - 1][axis];
        NbNodes = 1;
        Type = MeshVS_ET_Node;
        return true;
    }
    bool GetGeomType(const int ID, const bool IsElement, MeshVS_EntityType& Type) const override
    {
        Type = IsElement ? MeshVS_ET_Face : MeshVS_ET_Node;
        return IsElement ? ID == 1 : ID >= 1 && ID <= 3;
    }
    void* GetAddr(const int, const bool) const override { return nullptr; }
    bool GetNodesByElement(const int ID, NCollection_Array1<int>& NodeIDs, int& NbNodes) const override
    {
        if (ID != 1) return false;
        for (int node = 0; node < 3; ++node) NodeIDs(NodeIDs.Lower() + node) = node + 1;
        NbNodes = 3;
        return true;
    }
    const TColStd_PackedMapOfInteger& GetAllNodes() const override { return myNodes; }
    const TColStd_PackedMapOfInteger& GetAllElements() const override { return myElements; }

private:
    TColStd_PackedMapOfInteger myNodes, myElements;
};
#endif

std::string CheckMeshVS()
{
#ifdef CN_HAVE_MESHVS
    const int width = 200, height = 150;
    Scene scene = NewScene(width, height);
    const occ::handle<MeshVS_Mesh> mesh = new MeshVS_Mesh();
    mesh->SetDataSource(new TriangleSource());
    mesh->AddBuilder(new MeshVS_MeshPrsBuilder(mesh), true);
    mesh->GetDrawer()->SetColor(MeshVS_DA_InteriorColor, Quantity_NOC_RED);
    scene.Context->Display(mesh, MeshVS_DMF_Shading, 0, false);
    scene.View->FitAll(0.1, false);
    const int painted = PaintedPixels(scene, width, height);
    Require(painted > 200, std::to_string(painted) + " painted pixels");
    return "a MeshVS triangle drawn: " + std::to_string(painted) + " pixels";
#else
    throw std::runtime_error("TKMeshVS is not in this SDK");
#endif
}

std::string CheckD3DHost()
{
#ifdef CN_HAVE_D3DHOST
    // The driver of TKD3DHost: OpenGL drawn into a Direct3D 9 surface. Creating it loads d3d9.dll of Windows.
    const occ::handle<D3DHost_GraphicDriver> driver = new D3DHost_GraphicDriver();
    // TKD3DHost imports d3d9.dll: it is in the process since TKD3DHost was loaded.
    Require(GetModuleHandleW(L"d3d9.dll") != nullptr, "d3d9.dll of Windows is not in the process");
    return std::string("driver ") + driver->DynamicType()->Name() + " created; d3d9.dll of Windows in the process";
#else
    throw std::runtime_error("TKD3DHost is not in this SDK");
#endif
}

// ---- Resources -------------------------------------------------------------------------------------

// The variables that OCCT reads, for this process only. docs/SUPPORTED-FEATURES.md, section "Resources".
void SetResourceVariables(const fs::path& root)
{
    const std::vector<std::pair<const wchar_t*, const wchar_t*>> variables = {
        {L"CSF_MDTVTexturesDirectory", L"Textures"},     {L"CSF_ShadersDirectory", L"Shaders"},
        {L"CSF_StandardDefaults", L"StdResource"},       {L"CSF_StandardLiteDefaults", L"StdResource"},
        {L"CSF_PluginDefaults", L"StdResource"},         {L"CSF_XCAFDefaults", L"StdResource"},
        {L"CSF_TObjDefaults", L"StdResource"},           {L"CSF_XmlOcafResource", L"XmlOcafResource"},
        {L"CSF_CurrentUnitsDefaults", L"UnitsAPI"},      {L"CSF_MDTVCurrentUnitsDefaults", L"UnitsAPI"},
        {L"CSF_SHMessage", L"SHMessage"},                {L"CSF_XSMessage", L"XSMessage"},
        {L"CSF_TObjMessage", L"TObj"},                   {L"CSF_IGESDefaults", L"XSTEPResource"},
        {L"CSF_STEPDefaults", L"XSTEPResource"},
    };
    for (const auto& [name, folder] : variables) _wputenv_s(name, (root / folder).wstring().c_str());
}

std::string CheckTextures()
{
    // The folder: found through CSF_MDTVTexturesDirectory. Without it OCCT throws.
    const occ::handle<Graphic3d_Texture2D> texture = new Graphic3d_Texture2D(Graphic3d_NOT_2D_ALUMINUM);
    const TCollection_AsciiString folder = Graphic3d_TextureRoot::TexturesFolder();
    Require(!folder.IsEmpty(), "OCCT found no textures folder");
    // OCCT keeps paths in UTF-8.
    Require(fs::exists(fs::u8path(folder.ToCString()) / "2d_aluminum.rgb"), std::string("no 2d_aluminum.rgb in the folder that OCCT found: ") + folder.ToCString());
    // The image: predefined textures are SGI .rgb files. OCCT reads images through Windows (WIC) without
    // FreeImage; the result is measured, not assumed.
    const occ::handle<Image_PixMap> image = texture->GetImage(occ::handle<Image_SupportedFormats>());
    return std::string("textures folder found through CSF_MDTVTexturesDirectory; 2d_aluminum.rgb ")
           + (image.IsNull() ? "NOT decoded (no SGI reader without FreeImage)" : "decoded, " + std::to_string(image->SizeX()) + "x" + std::to_string(image->SizeY()));
}

std::string CheckUnitTables()
{
    // MDTVCurrentUnits says LENGTH: mm. Without CSF_MDTVCurrentUnitsDefaults, OCCT throws Resource_NoSuchResource.
    UnitsAPI::SetLocalSystem(UnitsAPI_MDTV);
    const std::string length = UnitsAPI::CurrentUnit("LENGTH");
    UnitsAPI::SetLocalSystem(UnitsAPI_SI);
    const std::string si = UnitsAPI::CurrentUnit("LENGTH");
    Require(length == "mm" && si == "m", "current length unit: MDTV '" + length + "', SI '" + si + "', expected mm and m");
    return "current length unit from UnitsAPI/MDTVCurrentUnits: mm; from CurrentUnits: m";
}

std::string CheckPlugin()
{
    // A BinXCAF document without DefineFormat: OCCT finds the format in StdResource/XCAF and the driver library
    // in StdResource/Plugin, then loads it by its name. This program does not link TKBinXCAF: only the plugin
    // mechanism can load it, and it must load TKBinXCAF<suffix>.dll, the library of this OCCT.
    const std::wstring own = L"TKBinXCAF" CN_SUFFIX_W L".dll";
    Require(GetModuleHandleW(own.c_str()) == nullptr, "TKBinXCAF" CN_SUFFIX ".dll is loaded before the check");
    const occ::handle<XCAFApp_Application> application = XCAFApp_Application::GetApplication();
    const TCollection_ExtendedString path(File("plugin.xbf").c_str(), true);
    {
        occ::handle<TDocStd_Document> document;
        application->NewDocument("BinXCAF", document);
        XCAFDoc_DocumentTool::ShapeTool(document->Main())->AddShape(Box());
        const PCDM_StoreStatus status = application->SaveAs(document, path);
        application->Close(document);
        Require(status == PCDM_SS_OK, "BinXCAF not saved, status " + std::to_string(status));
    }
    occ::handle<TDocStd_Document> document;
    const PCDM_ReaderStatus status = application->Open(path, document);
    Require(status == PCDM_RS_OK, "BinXCAF not opened, status " + std::to_string(status));
    NCollection_Sequence<TDF_Label> shapes;
    XCAFDoc_DocumentTool::ShapeTool(document->Main())->GetFreeShapes(shapes);
    application->Close(document);
    Require(shapes.Length() == 1, std::to_string(shapes.Length()) + " shapes read, expected 1");
    Require(GetModuleHandleW(own.c_str()) != nullptr, "TKBinXCAF" CN_SUFFIX ".dll is not loaded");
    Require(GetModuleHandleW(L"TKBinXCAF.dll") == nullptr, "TKBinXCAF.dll, a library of another OCCT, is loaded");
    return "BinXCAF saved and opened through StdResource/XCAF and StdResource/Plugin; TKBinXCAF" CN_SUFFIX ".dll loaded by the plugin mechanism";
}

// OCCT writes each byte of a non-ASCII path as its own character reference (&#xe8;&#xb5;...): an XML reader
// reads other characters. The check decodes the references as bytes, as OCCT wrote them, and says so.
std::string DecodeByteReferences(const std::string& text, bool& escaped)
{
    std::string out;
    escaped = false;
    for (size_t index = 0; index < text.size();)
    {
        if (text.compare(index, 3, "&#x") == 0)
        {
            const size_t end = text.find(';', index);
            if (end != std::string::npos)
            {
                out += static_cast<char>(std::stoi(text.substr(index + 3, end - index - 3), nullptr, 16));
                escaped = true;
                index = end + 1;
                continue;
            }
        }
        out += text[index++];
    }
    return out;
}

std::string CheckXmlSchema()
{
    // OCCT writes "<CSF_XmlOcafResource>/XmlOcaf.xsd" into the document, whether the file exists or not: the
    // check follows the path. The document then holds a path of this computer: docs/SUPPORTED-FEATURES.md.
    const occ::handle<TDocStd_Application> application = new TDocStd_Application();
    XmlDrivers::DefineFormat(application);
    SaveAndOpen(application, "XmlOcaf", "schema.xml");
    const std::string text = ReadText(File("schema.xml"));
    const std::string marker = "http://www.opencascade.org/OCAF/XML ";
    const size_t start = text.find(marker), end = text.find("XmlOcaf.xsd\"");
    Require(start != std::string::npos && end != std::string::npos && end > start, "no xsi:schemaLocation with XmlOcaf.xsd in the document");
    bool escaped = false;
    const std::string schema = DecodeByteReferences(text.substr(start + marker.size(), end + 11 - start - marker.size()), escaped);
    Require(fs::exists(fs::u8path(schema)), "the schema named by the document does not exist: " + schema);
    return "xsi:schemaLocation names XmlOcaf.xsd of XmlOcafResource, " + std::to_string(fs::file_size(fs::u8path(schema))) + " bytes"
           + (escaped ? "; the non-ASCII path is written one character reference per UTF-8 byte" : "");
}

// ---- Report ----------------------------------------------------------------------------------------

struct Result
{
    std::string Name;
    bool Passed;
    std::string Detail;
    double Seconds;
};

std::string Json(const std::string& text)
{
    std::string out;
    for (const char c : text)
    {
        switch (c)
        {
            case '"': out += "\\\""; break;
            case '\\': out += "\\\\"; break;
            case '\n': out += "\\n"; break;
            case '\r': break;
            case '\t': out += "\\t"; break;
            default:
                if (static_cast<unsigned char>(c) < 0x20) out += ' ';
                else out += c;
        }
    }
    return out;
}
} // namespace

int wmain(int argc, wchar_t** argv)
{
    if (argc < 3)
    {
        std::cerr << "Usage: functional.exe <report.json> <work folder> [--resources <folder> | --no-resources]\n";
        return 100;
    }
    const fs::path report = argv[1];
    const fs::path work = argv[2];
    fs::create_directories(work);
    Work = work.u8string().empty() ? "." : std::string(reinterpret_cast<const char*>(work.u8string().c_str()));

    wchar_t exe[MAX_PATH];
    GetModuleFileNameW(nullptr, exe, MAX_PATH);
    ResourceRoot = fs::path(exe).parent_path() / (L"resources-" + std::wstring(CN_LINE_W));
    for (int index = 3; index < argc; ++index)
    {
        const std::wstring option = argv[index];
        if (option == L"--no-resources") ResourceRoot.clear();
        else if (option == L"--resources" && index + 1 < argc) ResourceRoot = argv[++index];
    }
    if (!ResourceRoot.empty()) SetResourceVariables(ResourceRoot);
    // Quiet: OCCT writes its warnings to the standard output; the report keeps the results.
    Message::DefaultMessenger()->RemovePrinters(STANDARD_TYPE(Message_PrinterOStream));

    const std::vector<std::pair<const char*, std::function<std::string()>>> checks = {
        {"version", CheckVersion},       {"primitives", CheckPrimitives}, {"topology", CheckTopology},
        {"booleans", CheckBooleans},     {"fillet", CheckFillet},         {"chamfer", CheckChamfer},
        {"offset", CheckOffset},         {"hidden lines", CheckHiddenLines}, {"healing", CheckHealing},
        {"mesh", CheckMesh},             {"brep", CheckBrep},             {"step", CheckStep},
        {"iges", CheckIges},             {"stl", CheckStl},               {"obj", CheckObj},
        {"gltf", CheckGltf},             {"gltf draco", CheckGltfDraco},  {"ply", CheckPly},
        {"vrml", CheckVrml},             {"ocaf", CheckOcaf},             {"xcaf step", CheckXcaf},
        {"units", CheckUnits},           {"text", CheckText},             {"rendering", CheckRendering},
        {"meshvs", CheckMeshVS},         {"d3dhost", CheckD3DHost},
        {"resource textures", CheckTextures}, {"resource units", CheckUnitTables},
        {"resource plugin", CheckPlugin},     {"resource xml schema", CheckXmlSchema},
    };
    std::vector<Result> results;
    for (const auto& [name, body] : checks)
    {
        const auto start = std::chrono::steady_clock::now();
        Result result{name, false, "", 0.0};
        try
        {
            result.Detail = body();
            result.Passed = true;
        }
        catch (const Standard_Failure& failure)
        {
            result.Detail = std::string(failure.ExceptionType()) + ": " + (failure.GetMessageString() ? failure.GetMessageString() : "");
        }
        catch (const std::exception& error)
        {
            result.Detail = error.what();
        }
        catch (...)
        {
            result.Detail = "unknown exception";
        }
        result.Seconds = std::chrono::duration<double>(std::chrono::steady_clock::now() - start).count();
        results.push_back(result);
    }

    std::ofstream file(report, std::ios::binary);
    file << "{\n  \"resources\": \"" << Json(ResourceRoot.empty() ? "none" : "set") << "\",\n  \"checks\": [\n";
    int failures = 0;
    for (size_t index = 0; index < results.size(); ++index)
    {
        const Result& result = results[index];
        if (!result.Passed) ++failures;
        file << "    { \"name\": \"" << Json(result.Name) << "\", \"passed\": " << (result.Passed ? "true" : "false") << ", \"seconds\": "
             << Number(result.Seconds) << ", \"detail\": \"" << Json(result.Detail) << "\" }" << (index + 1 < results.size() ? "," : "") << "\n";
        std::cout << (result.Passed ? "passed  " : "FAILED  ") << result.Name << ": " << result.Detail << "\n";
    }
    file << "  ]\n}\n";
    std::cout << results.size() << " checks, " << failures << " failed\n";
    return failures;
}
