// The options that this program was compiled with, the types of the standard library that cross the interface of
// OCCT, and a real exchange of them with the libraries. Prints one line of JSON.
#include <BRepBuilderAPI_MakeShape.hxx>
#include <BRepPrimAPI_MakeBox.hxx>
#include <BRepTools.hxx>
#include <BRep_Builder.hxx>
#include <RWGltf_GltfJsonParser.hxx>
#include <Standard_Failure.hxx>
#include <TopoDS_Shape.hxx>
#include <TCollection_AsciiString.hxx>

#include <functional>
#include <iostream>
#include <map>
#include <sstream>
#include <string>
#include <vector>

#ifndef HAVE_RAPIDJSON
#error The configuration does not get the macros of OCCT.
#endif
#ifndef UNICODE
#error The configuration does not get the macros of OCCT.
#endif

int main()
{
    // A stream and its buffer, made here, filled and read by TKBRep.
    std::stringstream stream;
    BRepTools::Write(BRepPrimAPI_MakeBox(1., 2., 3.).Shape(), stream);
    TopoDS_Shape shape;
    BRep_Builder builder;
    BRepTools::Read(shape, stream, builder);
    const std::string text = stream.str();
    // An exception of the library, caught here.
    bool caught = false;
    try { BRepPrimAPI_MakeBox(0., 0., 0.).Shape(); } catch (const Standard_Failure&) { caught = true; }
    const bool passed = !shape.IsNull() && text.size() > 1000 && caught;
    std::cout << "{ \"passed\": " << (passed ? "true" : "false") << ", \"iteratorDebugLevel\": " << _ITERATOR_DEBUG_LEVEL << ", \"language\": " << _MSVC_LANG
              << ", \"string\": " << sizeof(std::string) << ", \"vector\": " << sizeof(std::vector<int>) << ", \"map\": " << sizeof(std::map<int, int>)
              << ", \"function\": " << sizeof(std::function<void()>) << ", \"stringstream\": " << sizeof(std::stringstream) << ", \"asserts\": "
#ifdef NDEBUG
              << "false"
#else
              << "true"
#endif
              << " }\n";
    return passed ? 0 : 1;
}
