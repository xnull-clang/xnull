// XNull mini compiler —— M1 loader + lexer
package mini

List<String> loadedFiles = []
// Warnings from the annotation pass.  They are printed by --sema/--emit-c and
// also baked into the generated program so xnull run/build users see them.
List<String> compilerWarnings = []
List<String> annotationIRJson = []
String loadBaseDir = ""
String loadRoot = ""
Bool xdkFullSource = false
String rootPackageName = ""
List<AstNode> unitDeclNodes = []
List<String> unitDeclPkgs = []
List<String> unitImportOwners = []
List<String> unitImportPkgs = []
List<String> ffiNames = []
List<String> ffiCNames = []
List<String> ffiRets = []
List<String> ffiParamSpecs = []
List<String> ffiErrParams = []
List<String> ffiErrRets = []

class Token {
    final String kind
    final String text
    final Int line
    final Int col

    Token(String kind, String text, Int line, Int col) {
        self.kind = kind
        self.text = text
        self.line = line
        self.col = col
    }
}



class AstNode {
    final String kind
    final String text
    final Int line
    final Int col
    final List<AstNode> kids
    // Annotation uses attached to this declaration/member.  They are kept
    // outside `kids` so existing semantic/codegen passes keep their shape.
    List<AstNode> annotations
    List<AstNode> typeAnnotations
    String packageName
    String resolvedAnnotationName
    String annotationError
    Bool isFinalField

    AstNode(String kind, String text, Int line, Int col) {
        self.kind = kind
        self.text = text
        self.line = line
        self.col = col
        self.kids = []
        self.annotations = []
        self.typeAnnotations = []
        self.packageName = ""
        self.resolvedAnnotationName = ""
        self.annotationError = ""
        self.isFinalField = false
    }

    Void add(AstNode kid) {
        kids.push(kid)
    }

    Void annotate(AstNode use) {
        annotations.push(use)
    }

    Void setKid(Int idx, AstNode v) {
        List<AstNode> tmp = []
        Int i = 0
        while i < kids.length() {
            if i == idx {
                tmp.push(v)
            } else {
                tmp.push(kids.get(i))
            }
            i = i + 1
        }
        while kids.length() > 0 {
            kids.remove(kids.length() - 1)
        }
        i = 0
        while i < tmp.length() {
            kids.push(tmp.get(i))
            i = i + 1
        }
    }

    Void dump(Int depth) {
        String pad = ""
        Int i = 0
        while i < depth {
            pad = pad + "  "
            i = i + 1
        }
        if text == "" {
            print(pad + kind)
        } else {
            print(pad + kind + ": " + text)
        }
        Int ai = 0
        while ai < annotations.length() {
            AstNode ann = annotations.get(ai)
            ann.dump(depth + 1)
            ai = ai + 1
        }
        if typeAnnotations.length() > 0 {
            print(pad + "  TypeUse")
            Int ti = 0
            while ti < typeAnnotations.length() {
                typeAnnotations.get(ti).dump(depth + 2)
                ti = ti + 1
            }
        }
        Int j = 0
        while j < kids.length() {
            AstNode kid = kids.get(j)
            kid.dump(depth + 1)
            j = j + 1
        }
    }
}

class Parser {
    final List<Token> ts
    Int pos
    String error
    String errorCode
    Int errorLine
    Int errorCol

    Parser(List<Token> ts) {
        self.ts = ts
        self.pos = 0
        self.error = ""
        self.errorCode = ""
        self.errorLine = 1
        self.errorCol = 1
    }

    Bool hasError() {
        return self.error != ""
    }

    Token peek() {
        if self.pos < self.ts.length() {
            return self.ts.get(self.pos)
        }
        return new Token("eof", "", 1, 1)
    }

    Token advance() {
        Token t = self.peek()
        if self.pos < self.ts.length() - 1 {
            self.pos = self.pos + 1
        }
        return t
    }

    Bool eof() {
        Token t = self.peek()
        return t.kind == "eof"
    }

    Bool at(String text) {
        if self.hasError() {
            return false
        }
        Token t = self.peek()
        return t.text == text
    }

    Bool kind(String k) {
        if self.hasError() {
            return false
        }
        Token t = self.peek()
        return t.kind == k
    }

    Bool eat(String text) {
        if self.at(text) {
            self.advance()
            return true
        }
        return false
    }

    Token expect(String text) {
        if self.at(text) {
            return self.advance()
        }
        self.fail("expected " + text)
        return self.peek()
    }

    Void fail(String msg) {
        if self.error == "" {
            Token t = self.peek()
            self.error = msg
            self.errorLine = t.line
            self.errorCol = t.col
        }
    }

    AstNode node(String kindName, String text, Token t) {
        return new AstNode(kindName, text, t.line, t.col)
    }

    Bool atAnnotationStart() {
        return self.at("@") && (self.look(1).kind == "ident" || self.look(1).kind == "kw")
    }

    Bool atAnnotationDecl() {
        return self.at("@") && self.look(1).text == "annotation"
    }

    AstNode parseAnnotationUse() {
        Token at = self.expect("@")
        if !self.kind("ident") && !self.kind("kw") {
            self.fail("expected annotation name")
            return self.node("error", "", at)
        }
        Token nt = self.advance()
        AstNode use = new AstNode("AnnotationUse", nt.text, at.line, at.col)
        if self.eat("(") {
            Int idx = 0
            if !self.at(")") {
                while !self.hasError() {
                    Token at2 = self.peek()
                    AstNode arg = new AstNode("AnnotationArg", str(idx), at2.line, at2.col)
                    if self.atAnnotationStart() && !self.atAnnotationDecl() {
                        arg.add(self.parseAnnotationUse())
                    } else {
                        arg.add(self.parseExpr())
                    }
                    use.add(arg)
                    idx = idx + 1
                    if !self.eat(",") {
                        break
                    }
                }
            }
            self.expect(")")
        }
        return use
    }

    List<AstNode> parseAnnotations() {
        List<AstNode> uses = []
        while self.atAnnotationStart() && !self.atAnnotationDecl() {
            uses.push(self.parseAnnotationUse())
        }
        return uses
    }

    Void attachAnnotations(AstNode n, List<AstNode> uses) {
        Int i = 0
        while i < uses.length() {
            n.annotate(uses.get(i))
            i = i + 1
        }
    }

    AstNode parseAnnotationDecl() {
        Token at = self.expect("@")
        self.expect("annotation")
        if !self.kind("ident") {
            self.fail("expected annotation name")
            return self.node("error", "", at)
        }
        Token nt = self.advance()
        AstNode d = new AstNode("AnnotationDecl", nt.text, at.line, at.col)
        self.expect("{")
        while !self.hasError() && !self.at("}") && !self.eof() {
            while self.at("final") || self.at("public") || self.at("private") || self.at("protected") {
                self.advance()
            }
            String ty = self.parseType()
            if !self.kind("ident") {
                self.fail("expected annotation field name")
                break
            }
            Token ft = self.advance()
            AstNode f = new AstNode("AnnotationField", ty + " " + ft.text, ft.line, ft.col)
            if self.eat("=") {
                if self.atAnnotationStart() && !self.atAnnotationDecl() {
                    f.add(self.parseAnnotationUse())
                } else {
                    f.add(self.parseExpr())
                }
            }
            self.eat(";")
            d.add(f)
        }
        self.expect("}")
        return d
    }

    AstNode parse() {
        AstNode program = new AstNode("Program", "", 1, 1)
        while !self.hasError() && !self.eof() {
            AstNode d = self.parseTop()
            if !self.hasError() && d.kind != "error" {
                program.add(d)
            }
        }
        return program
    }

    String parsePath() {
        String path = ""
        if !self.kind("ident") && !self.kind("kw") {
            self.fail("expected package/import name")
            return path
        }
        Token first = self.advance()
        path = first.text
        while self.eat(".") {
            if !self.kind("ident") && !self.kind("kw") {
                self.fail("expected name after .")
                return path
            }
            Token part = self.advance()
            path = path + "." + part.text
        }
        return path
    }

    AstNode parseTop() {
        Token t = self.peek()
        if self.atAnnotationDecl() {
            return self.parseAnnotationDecl()
        }
        if self.atAnnotationStart() {
            List<AstNode> anns = self.parseAnnotations()
            if self.atAnnotationDecl() {
                AstNode ad = self.parseAnnotationDecl()
                self.attachAnnotations(ad, anns)
                return ad
            }
            AstNode d = self.parseTop()
            self.attachAnnotations(d, anns)
            return d
        }
        if self.at("package") {
            self.advance()
            String name = self.parsePath()
            AstNode n = self.node("Package", name, t)
            self.eat(";")
            return n
        }
        if self.at("import") {
            self.advance()
            String name = self.parsePath()
            AstNode n = self.node("Import", name, t)
            self.eat(";")
            return n
        }
        if self.at("final") || self.at("abstract") || self.at("public") {
            self.advance()
            return self.parseTop()
        }
        if self.at("class") {
            return self.parseClassDecl("Class")
        }
        if self.at("struct") {
            return self.parseClassDecl("Struct")
        }
        if self.at("enum") {
            return self.parseEnum()
        }
        if self.at("protocol") {
            return self.parseProtocol()
        }
        if self.at("static") {
            return self.parseFunc()
        }
        if self.kind("kw") {
            return self.parseFunc()
        }
        if self.kind("ident") {
            // 顶层字段：`List<String> names = []`，与函数声明区分。
            Int save = self.pos
            String ty = self.parseType()
            if self.kind("ident") {
                Token nt = self.advance()
                if self.at("=") || self.at(";") {
                    AstNode f = self.node("TopField", ty + " " + nt.text, nt)
                    if self.eat("=") {
                        f.add(self.parseExpr())
                    }
                    self.eat(";")
                    return f
                }
            }
            self.pos = save
            return self.parseFunc()
        }
        self.fail("unexpected top-level token: " + t.text)
        return self.node("error", t.text, t)
    }

    AstNode parseClassDecl(String kindName) {
        Token t = self.peek()
        self.advance()
        if !self.kind("ident") {
            self.fail("expected type name")
            return self.node("error", "", t)
        }
        Token nt = self.advance()
        String name = nt.text
        AstNode cls = self.node(kindName, name, t)
        if self.eat("<") {
            AstNode tp = self.node("TypeParams", "", t)
            while !self.hasError() && !self.at(">") {
                List<AstNode> panns = self.parseAnnotations()
                if !self.kind("ident") {
                    self.fail("expected type parameter")
                    break
                }
                Token pn = self.advance()
                AstNode tpn = new AstNode("TypeParam", pn.text, pn.line, pn.col)
                self.attachAnnotations(tpn, panns)
                tp.add(tpn)
                if !self.eat(",") {
                    break
                }
            }
            self.expect(">")
            cls.add(tp)
        }
        if self.eat(":") {
            String base = self.parseType()
            cls.add(new AstNode("Base", base, t.line, t.col))
        }
        if self.eat("implements") {
            while !self.hasError() {
                String pn = self.parseType()
                cls.add(new AstNode("Implements", pn, t.line, t.col))
                if !self.eat(",") {
                    break
                }
            }
        }
        self.expect("{")
        while !self.hasError() && !self.at("}") && !self.eof() {
            List<AstNode> memberAnns = self.parseAnnotations()
            Bool isStatic = false
            Bool isFinal = false
            Bool hasVisibility = false
            while self.at("static") || self.at("final") || self.at("public") || self.at("private") || self.at("protected") {
                if self.at("static") {
                    isStatic = true
                }
                if self.at("final") {
                    isFinal = true
                }
                if self.at("public") || self.at("private") || self.at("protected") {
                    hasVisibility = true
                }
                self.advance()
            }
            if self.at("deinit") {
                Token dt = self.advance()
                if kindName != "Class" {
                    self.fail("deinit is only allowed in class")
                    return cls
                }
                if isStatic {
                    self.fail("deinit cannot be static")
                    return cls
                }
                if hasVisibility {
                    self.fail("deinit cannot have a visibility modifier")
                    return cls
                }
                AstNode d = self.node("Deinit", "", dt)
                self.expect("(")
                if !self.hasError() && !self.at(")") {
                    self.fail("deinit cannot have parameters")
                    return cls
                }
                self.expect(")")
                d.add(self.parseBlock())
                self.attachAnnotations(d, memberAnns)
                cls.add(d)
                continue
            }
            String ty = self.parseType()
            if self.at("(") && ty == name {
                Token ct = self.peek()
                AstNode ctor = self.node("Ctor", name, ct)
                self.expect("(")
                if !self.at(")") {
                    while !self.hasError() {
                        List<AstNode> parms = self.parseAnnotations()
                        String pt = self.parseType()
                        if !self.kind("ident") {
                            self.fail("expected constructor parameter name")
                            break
                        }
                        Token pn = self.advance()
                        AstNode prm = new AstNode("Param", pt + " " + pn.text, ct.line, ct.col)
                        self.attachAnnotations(prm, parms)
                        ctor.add(prm)
                        if !self.eat(",") {
                            break
                        }
                    }
                }
                self.expect(")")
                ctor.add(self.parseBlock())
                self.attachAnnotations(ctor, memberAnns)
                cls.add(ctor)
                continue
            }
            if self.at("deinit") {
                self.fail("deinit cannot declare a return type")
                break
            }
            if !self.kind("ident") {
                self.fail("expected member name")
                break
            }
            Token mt = self.advance()
            String mn = mt.text
            if mn == "deinit" {
                self.fail("deinit cannot declare a return type")
                return cls
            }
            Bool hasMethodTypeParams = false
            AstNode methodTypeParams = new AstNode("None", "", mt.line, mt.col)
            if self.at("<") {
                self.advance()
                methodTypeParams = new AstNode("TypeParams", "", mt.line, mt.col)
                while !self.hasError() && !self.at(">") {
                    List<AstNode> panns = self.parseAnnotations()
                    if !self.kind("ident") {
                        self.fail("expected method type parameter")
                        break
                    }
                    Token pn = self.advance()
                    AstNode tpn = new AstNode("TypeParam", pn.text, pn.line, pn.col)
                    self.attachAnnotations(tpn, panns)
                    methodTypeParams.add(tpn)
                    if !self.eat(",") {
                        break
                    }
                }
                self.expect(">")
                hasMethodTypeParams = true
            }
            if self.at("(") {
                AstNode m = self.node("Method", mn, mt)
                if isStatic {
                    m.add(new AstNode("Static", "", mt.line, mt.col))
                }
                m.add(new AstNode("Ret", ty, mt.line, mt.col))
                if hasMethodTypeParams { m.add(methodTypeParams) }
                self.advance()
                if !self.at(")") {
                    while !self.hasError() {
                        List<AstNode> parms = self.parseAnnotations()
                        String pt = self.parseType()
                        if !self.kind("ident") {
                            self.fail("expected parameter name")
                            break
                        }
                        Token pn = self.advance()
                        AstNode prm = new AstNode("Param", pt + " " + pn.text, mt.line, mt.col)
                        self.attachAnnotations(prm, parms)
                        m.add(prm)
                        if !self.eat(",") {
                            break
                        }
                    }
                }
                self.expect(")")
                m.add(self.parseBlock())
                self.attachAnnotations(m, memberAnns)
                cls.add(m)
            } else {
                AstNode f = self.node("Field", ty + " " + mn, mt)
                if isStatic {
                    f.add(new AstNode("Static", "", mt.line, mt.col))
                }
                if isFinal {
                    f.isFinalField = true
                }
                if self.eat("=") {
                    f.add(self.parseExpr())
                }
                self.eat(";")
                self.attachAnnotations(f, memberAnns)
                cls.add(f)
            }
        }
        self.expect("}")
        return cls
    }

    AstNode parseEnum() {
        Token t = self.peek()
        self.advance()
        if !self.kind("ident") {
            self.fail("expected enum name")
            return self.node("error", "", t)
        }
        Token nt = self.advance()
        AstNode e = self.node("Enum", nt.text, t)
        self.expect("{")
        Bool data = false
        while !self.hasError() && !self.at("}") && !self.eof() {
            List<AstNode> itemAnns = self.parseAnnotations()
            if self.at("deinit") {
                self.fail("deinit is only allowed in class")
                break
            }
            if !self.kind("ident") {
                self.fail("expected enum item")
                break
            }
            Token it = self.advance()
            AstNode item = self.node("EnumItem", it.text, it)
            if self.eat("(") {
                if !data {
                    e.add(new AstNode("Data", "", it.line, it.col))
                }
                data = true
                if !self.at(")") {
                    while !self.hasError() {
                        item.add(self.parseExpr())
                        if !self.eat(",") {
                            break
                        }
                    }
                }
                self.expect(")")
            } else if self.eat("=") {
                item.add(self.parseExpr())
            }
            self.attachAnnotations(item, itemAnns)
            e.add(item)
            if self.eat(",") {
                continue
            }
            if self.eat(";") {
                break
            }
            break
        }
        if !self.at("}") {
            data = true
            while !self.hasError() && !self.at("}") && !self.eof() {
                List<AstNode> memberAnns = self.parseAnnotations()
                while self.at("static") || self.at("final") || self.at("public") ||
                      self.at("private") || self.at("protected") {
                    self.advance()
                }
                if self.at("deinit") {
                    self.fail("deinit is only allowed in class")
                    break
                }
                String ty = self.parseType()
                if self.at("(") && ty == e.text {
                    Token ct = self.peek()
                    AstNode ctor = self.node("Ctor", e.text, ct)
                    self.expect("(")
                    if !self.at(")") {
                        while !self.hasError() {
                            List<AstNode> parms = self.parseAnnotations()
                            String pt = self.parseType()
                            if !self.kind("ident") {
                                self.fail("expected constructor parameter name")
                                break
                            }
                            Token pn = self.advance()
                            AstNode prm = new AstNode("Param", pt + " " + pn.text, ct.line, ct.col)
                            self.attachAnnotations(prm, parms)
                            ctor.add(prm)
                            if !self.eat(",") {
                                break
                            }
                        }
                    }
                    self.expect(")")
                    ctor.add(self.parseBlock())
                    self.attachAnnotations(ctor, memberAnns)
                    e.add(ctor)
                    continue
                }
                if !self.kind("ident") {
                    self.fail("expected enum member")
                    break
                }
                Token mt = self.advance()
                if self.at("(") {
                    AstNode m = self.node("Method", mt.text, mt)
                    m.add(new AstNode("Ret", ty, mt.line, mt.col))
                    self.advance()
                    if !self.at(")") {
                        while !self.hasError() {
                            List<AstNode> parms = self.parseAnnotations()
                            String pt = self.parseType()
                            if !self.kind("ident") {
                                self.fail("expected parameter name")
                                break
                            }
                            Token pn = self.advance()
                            AstNode prm = new AstNode("Param", pt + " " + pn.text, mt.line, mt.col)
                            self.attachAnnotations(prm, parms)
                            m.add(prm)
                            if !self.eat(",") {
                                break
                            }
                        }
                    }
                    self.expect(")")
                    m.add(self.parseBlock())
                    self.attachAnnotations(m, memberAnns)
                    e.add(m)
                } else {
                    AstNode f = self.node("Field", ty + " " + mt.text, mt)
                    if self.eat("=") {
                        f.add(self.parseExpr())
                    }
                    self.eat(";")
                    self.attachAnnotations(f, memberAnns)
                    e.add(f)
                }
            }
        }
        self.expect("}")
        return e
    }

    AstNode parseProtocol() {
        Token t = self.peek()
        self.advance()
        if !self.kind("ident") {
            self.fail("expected protocol name")
            return self.node("error", "", t)
        }
        Token nt = self.advance()
        AstNode p = self.node("Protocol", nt.text, t)
        if self.eat(":") {
            while !self.hasError() {
                String bn = self.parseType()
                p.add(new AstNode("Extends", bn, t.line, t.col))
                if !self.eat(",") {
                    break
                }
            }
        }
        self.expect("{")
        while !self.hasError() && !self.at("}") && !self.eof() {
            List<AstNode> sigAnns = self.parseAnnotations()
            if self.at("deinit") {
                self.fail("deinit is only allowed in class")
                break
            }
            String rt = self.parseType()
            if !self.kind("ident") {
                self.fail("expected protocol method name")
                break
            }
            Token mn = self.advance()
            AstNode m = self.node("Sig", mn.text, mn)
            m.add(new AstNode("Ret", rt, mn.line, mn.col))
            self.expect("(")
            if !self.at(")") {
                while !self.hasError() {
                    List<AstNode> parms = self.parseAnnotations()
                    String pt = self.parseType()
                    if !self.kind("ident") {
                        self.fail("expected parameter name")
                        break
                    }
                    Token pn = self.advance()
                    AstNode prm = new AstNode("Param", pt + " " + pn.text, mn.line, mn.col)
                    self.attachAnnotations(prm, parms)
                    m.add(prm)
                    if !self.eat(",") {
                        break
                    }
                }
            }
            self.expect(")")
            self.expect(";")
            self.attachAnnotations(m, sigAnns)
            p.add(m)
        }
        self.expect("}")
        return p
    }

    AstNode parseFunc() {
        Token t = self.peek()
        if self.eat("static") {
            // static is optional in this parser; visibility is not part of the AST yet.
        }
        String rt = self.parseType()
        if !self.kind("ident") {
            self.fail("expected function name")
            return self.node("error", "", t)
        }
        Token nameToken = self.advance()
        String name = nameToken.text
        AstNode fn = self.node("Func", name, t)
        fn.add(new AstNode("Ret", rt, t.line, t.col))
        if self.eat("<") {
            AstNode tp = new AstNode("TypeParams", "", t.line, t.col)
            while !self.hasError() && !self.at(">") {
                List<AstNode> panns = self.parseAnnotations()
                if !self.kind("ident") {
                    self.fail("expected type parameter")
                    break
                }
                Token pn = self.advance()
                AstNode tpn = new AstNode("TypeParam", pn.text, pn.line, pn.col)
                self.attachAnnotations(tpn, panns)
                tp.add(tpn)
                if !self.eat(",") {
                    break
                }
            }
            fn.add(tp)
            self.expect(">")
        }
        self.expect("(")
        if !self.at(")") {
            while !self.hasError() {
                List<AstNode> parms = self.parseAnnotations()
                String pt = self.parseType()
                if !self.kind("ident") {
                    self.fail("expected parameter name")
                    break
                }
                Token pnToken = self.advance()
                String pn = pnToken.text
                AstNode prm = new AstNode("Param", pt + " " + pn, t.line, t.col)
                self.attachAnnotations(prm, parms)
                fn.add(prm)
                if !self.eat(",") {
                    break
                }
            }
        }
        self.expect(")")
        fn.add(self.parseBlock())
        return fn
    }

    Bool looksLikeTypeArgs() {
        if !self.at("<") {
            return false
        }
        Int depth = 0
        Int j = 0
        while true {
            Token t = self.look(j)
            if t.kind == "eof" {
                return false
            }
            if t.text == "<" {
                depth = depth + 1
            } else if t.text == ">" {
                depth = depth - 1
                if depth == 0 {
                    return self.look(j + 1).text == "("
                }
            } else if t.kind == "ident" {
                /* type name */
            } else if t.text == "." || t.text == "," || t.text == "?" ||
                      t.text == "[" || t.text == "]" || t.text == "(" ||
                      t.text == ")" || t.text == "->" {
                /* type punctuation */
            } else {
                return false
            }
            j = j + 1
        }
        return false
    }

    String parseTypeArgsText() {
        self.expect("<")
        String res = ""
        while !self.hasError() && !self.at(">") {
            if res != "" {
                res = res + ","
            }
            res = res + self.parseType()
            if !self.eat(",") {
                break
            }
        }
        self.expect(">")
        return res
    }

    Bool typeHasFuncSuffix() {
        if !self.at("(") {
            return false
        }
        Int depth = 0
        Int j = 0
        while true {
            Token t = self.look(j)
            if t.kind == "eof" {
                return false
            }
            if t.text == "(" {
                depth = depth + 1
            } else if t.text == ")" {
                depth = depth - 1
                if depth == 0 {
                    Token after = self.look(j + 1)
                    return after.kind == "ident"
                }
            }
            j = j + 1
        }
        return false
    }

    String parseType() {
        if self.at("final") {
            self.advance()
        }
        if !self.kind("ident") && !self.kind("kw") {
            self.fail("expected type")
            return ""
        }
        Token t = self.advance()
        String ty = t.text
        while self.eat(".") {
            Token part = self.advance()
            ty = ty + "." + part.text
        }
        if self.eat("<") {
            ty = ty + "<"
            Int depth = 1
            while !self.hasError() && depth > 0 {
                if self.eof() {
                    self.fail("unterminated type arguments")
                    return ty
                }
                if self.at("<") {
                    depth = depth + 1
                } else if self.at(">") {
                    depth = depth - 1
                }
                Token part = self.advance()
                ty = ty + part.text
            }
        }
        if self.typeHasFuncSuffix() {
            self.advance()
            ty = ty + "("
            if !self.at(")") {
                while !self.hasError() {
                    ty = ty + self.parseType()
                    if !self.eat(",") {
                        break
                    }
                    ty = ty + ","
                }
            }
            self.expect(")")
            ty = ty + ")"
        }
        if self.eat("[") {
            self.expect("]")
            ty = ty + "[]"
        }
        if self.eat("?") {
            ty = ty + "?"
        }
        return ty
    }

    String parseNewType() {
        if !self.kind("ident") && !self.kind("kw") {
            self.fail("expected type")
            return ""
        }
        Token t = self.advance()
        String ty = t.text
        while self.eat(".") {
            Token part = self.advance()
            ty = ty + "." + part.text
        }
        if self.eat("<") {
            ty = ty + "<"
            Int depth = 1
            while !self.hasError() && depth > 0 {
                if self.at("<") {
                    depth = depth + 1
                } else if self.at(">") {
                    depth = depth - 1
                }
                Token part = self.advance()
                ty = ty + part.text
            }
        }
        if self.eat("[") {
            self.expect("]")
            ty = ty + "[]"
        }
        return ty
    }

    AstNode parseBlock() {
        Token t = self.peek()
        AstNode block = self.node("Block", "", t)
        self.expect("{")
        while !self.hasError() && !self.at("}") && !self.eof() {
            if self.atAnnotationDecl() {
                block.add(self.parseAnnotationDecl())
            } else {
                List<AstNode> stAnns = self.parseAnnotations()
                AstNode st = self.parseStmt()
                self.attachAnnotations(st, stAnns)
                block.add(st)
            }
        }
        self.expect("}")
        return block
    }

    AstNode parseCaseBody() {
        Token t = self.peek()
        AstNode block = self.node("Block", "", t)
        while !self.hasError() && !self.at("case") && !self.at("default") &&
              !self.at("}") && !self.eof() {
            block.add(self.parseStmt())
        }
        return block
    }

    Token look(Int n) {
        Int i = self.pos + n
        if i >= 0 && i < self.ts.length() {
            return self.ts.get(i)
        }
        return new Token("eof", "", 1, 1)
    }

    Bool isLocalDecl() {
        Token a = self.look(0)
        Token b = self.look(1)
        Token c = self.look(2)
        if !(a.kind == "ident" || a.kind == "kw") {
            return false
        }
        if b.kind == "ident" {
            return c.text == "="
        }
        if b.text == "?" {
            return self.look(3).text == "=" || self.look(3).text == ";"
        }
        if b.text == "[" {
            Token d = self.look(2)
            Token e = self.look(3)
            if d.text == "]" && e.kind == "ident" {
                return true
            }
        }
        if b.text == "<" {
            Int depth = 1
            Int j = 2
            while depth > 0 {
                Token t = self.look(j)
                if t.kind == "eof" {
                    return false
                }
                if t.text == "<" {
                    depth = depth + 1
                }
                if t.text == ">" {
                    depth = depth - 1
                }
                j = j + 1
            }
            Token name = self.look(j)
            if name.kind == "ident" {
                return true
            }
            if name.text == "(" {
                Int funcDepth = 1
                Int funcIndex = j + 1
                while funcDepth > 0 {
                    Token token = self.look(funcIndex)
                    if token.kind == "eof" {
                        return false
                    }
                    if token.text == "(" {
                        funcDepth = funcDepth + 1
                    } else if token.text == ")" {
                        funcDepth = funcDepth - 1
                    }
                    funcIndex = funcIndex + 1
                }
                Token funcName = self.look(funcIndex)
                return funcName.kind == "ident" && self.look(funcIndex + 1).text == "="
            }
            return false
        }
        if b.text == "(" {
            Int depth = 1
            Int j = 2
            while depth > 0 {
                Token t = self.look(j)
                if t.kind == "eof" {
                    return false
                }
                if t.text == "(" {
                    depth = depth + 1
                } else if t.text == ")" {
                    depth = depth - 1
                }
                j = j + 1
            }
            return self.look(j).kind == "ident" && self.look(j).line == a.line
        }
        return false
    }

    AstNode parseLocal() {
        Token t = self.peek()
        String ty = self.parseType()
        Token name = self.advance()
        self.expect("=")
        AstNode init = self.parseExpr()
        self.eat(";")
        AstNode n = self.node("Local", ty + " " + name.text, t)
        n.add(init)
        return n
    }

    AstNode parseStmt() {
        Token t = self.peek()
        if self.kind("ident") && self.look(1).text == ":" {
            Token name = self.advance()
            self.advance()
            AstNode n = self.node("Label", name.text, t)
            if !self.at("}") && !self.at(";") && !self.eof() {
                n.add(self.parseStmt())
            } else {
                self.eat(";")
            }
            return n
        }
        if self.isLocalDecl() {
            return self.parseLocal()
        }
        if self.eat("goto") {
            if !self.kind("ident") {
                self.fail("expected goto label")
                return self.node("error", "", t)
            }
            Token name = self.advance()
            self.eat(";")
            return self.node("Goto", name.text, t)
        }
        if self.eat("defer") || self.eat("errdefer") {
            Bool isErr = false
            if t.text == "errdefer" {
                isErr = true
            }
            AstNode n = self.node("Defer", t.text, t)
            n.add(self.parseStmt())
            return n
        }
        if self.eat("for") {
            if !self.kind("ident") {
                self.fail("expected for-in variable")
                return self.node("error", "", t)
            }
            Token v = self.advance()
            self.expect("in")
            AstNode first = self.parseExpr()
            if self.at("..") {
                self.advance()
                String op = ".."
                if self.eat(".") {
                    op = "..."
                } else if self.eat("<") {
                    op = "..<"
                } else {
                    self.fail("expected . or < after ..")
                    return self.node("error", "", t)
                }
                AstNode n = self.node("ForRange", op + " " + v.text, t)
                n.add(first)
                n.add(self.parseExpr())
                n.add(self.parseBlock())
                return n
            }
            AstNode n = self.node("ForIn", v.text, t)
            n.add(first)
            n.add(self.parseBlock())
            return n
        }
        if self.eat("return") {
            AstNode n = self.node("Return", "", t)
            if !self.at("}") && !self.at(";") && !self.eof() {
                n.add(self.parseExpr())
            }
            self.eat(";")
            return n
        }
        if self.eat("if") {
            AstNode n = self.node("If", "", t)
            n.add(self.parseExpr())
            n.add(self.parseBlock())
            if self.eat("else") {
                if self.at("if") {
                    AstNode eb = self.node("Block", "", t)
                    eb.add(self.parseStmt())
                    n.add(eb)
                } else {
                    n.add(self.parseBlock())
                }
            }
            return n
        }
        if self.eat("do") {
            AstNode n = self.node("DoWhile", "", t)
            n.add(self.parseBlock())
            self.expect("while")
            n.add(self.parseExpr())
            self.eat(";")
            return n
        }
        if self.eat("while") {
            AstNode n = self.node("While", "", t)
            n.add(self.parseExpr())
            n.add(self.parseBlock())
            return n
        }
        if self.eat("switch") {
            AstNode n = self.node("Switch", "", t)
            n.add(self.parseExpr())
            self.expect("{")
            Bool seenDefault = false
            while !self.hasError() && !self.at("}") && !self.eof() {
                if self.eat("case") {
                    if seenDefault {
                        self.fail("case after default")
                        break
                    }
                    AstNode c = self.node("Case", "", t)
                    c.add(self.parseExpr())
                    self.expect(":")
                    c.add(self.parseCaseBody())
                    n.add(c)
                } else if self.eat("default") {
                    if seenDefault {
                        self.fail("duplicate default")
                        break
                    }
                    seenDefault = true
                    self.expect(":")
                    AstNode d = self.node("Default", "", t)
                    d.add(self.parseCaseBody())
                    n.add(d)
                } else {
                    self.fail("expected case or default")
                    break
                }
            }
            self.expect("}")
            return n
        }
        if self.eat("throw") {
            AstNode n = self.node("Throw", "", t)
            n.add(self.parseExpr())
            self.eat(";")
            return n
        }
        if self.eat("break") {
            self.eat(";")
            return self.node("Break", "", t)
        }
        if self.eat("continue") {
            self.eat(";")
            return self.node("Continue", "", t)
        }
        AstNode e = self.parseExpr()
        if self.eat("=") {
            AstNode a = self.node("Assign", "=", t)
            a.add(e)
            a.add(self.parseExpr())
            self.eat(";")
            return a
        }
        self.eat(";")
        AstNode n = self.node("ExprStmt", "", t)
        n.add(e)
        return n
    }

    AstNode parseExpr() {
        if self.atAnnotationStart() && !self.atAnnotationDecl() {
            AstNode use = self.parseAnnotationUse()
            AstNode n = new AstNode("AnnotatedExpr", "", use.line, use.col)
            n.add(use)
            n.add(self.parseExpr())
            return n
        }
        AstNode cond = self.parseOr()
        if self.eat("?") {
            AstNode n = new AstNode("Ternary", "", cond.line, cond.col)
            n.add(cond)
            n.add(self.parseExpr())
            self.expect(":")
            n.add(self.parseExpr())
            return n
        }
        return cond
    }

    AstNode parseOr() {
        AstNode left = self.parseAnd()
        while !self.hasError() && self.at("||") {
            Token op = self.advance()
            AstNode n = self.node("Binary", op.text, op)
            n.add(left)
            n.add(self.parseAnd())
            left = n
        }
        return left
    }

    AstNode parseAnd() {
        AstNode left = self.parseEquality()
        while !self.hasError() && self.at("&&") {
            Token op = self.advance()
            AstNode n = self.node("Binary", op.text, op)
            n.add(left)
            n.add(self.parseEquality())
            left = n
        }
        return left
    }

    AstNode parseEquality() {
        AstNode left = self.parseRel()
        while !self.hasError() && (self.at("==") || self.at("!=")) {
            Token op = self.advance()
            AstNode n = self.node("Binary", op.text, op)
            n.add(left)
            n.add(self.parseRel())
            left = n
        }
        return left
    }

    AstNode parseRel() {
        AstNode left = self.parseBitOr()
        while !self.hasError() && (self.at("<") || self.at("<=") || self.at(">") || self.at(">=")) {
            Token op = self.advance()
            AstNode n = self.node("Binary", op.text, op)
            n.add(left)
            n.add(self.parseBitOr())
            left = n
        }
        return left
    }

    AstNode parseBitOr() {
        AstNode left = self.parseBitXor()
        while !self.hasError() && self.at("|") {
            Token op = self.advance()
            AstNode n = self.node("Binary", op.text, op)
            n.add(left)
            n.add(self.parseBitXor())
            left = n
        }
        return left
    }

    AstNode parseBitXor() {
        AstNode left = self.parseBitAnd()
        while !self.hasError() && self.at("^") {
            Token op = self.advance()
            AstNode n = self.node("Binary", op.text, op)
            n.add(left)
            n.add(self.parseBitAnd())
            left = n
        }
        return left
    }

    AstNode parseBitAnd() {
        AstNode left = self.parseShift()
        while !self.hasError() && self.at("&") {
            Token op = self.advance()
            AstNode n = self.node("Binary", op.text, op)
            n.add(left)
            n.add(self.parseShift())
            left = n
        }
        return left
    }

    AstNode parseShift() {
        AstNode left = self.parseAdd()
        while !self.hasError() {
            Bool right = self.at(">") && self.look(1).text == ">"
            if !self.at("<<") && !right {
                break
            }
            Token op = self.advance()
            String opt = op.text
            if right {
                self.advance()
                opt = ">>"
            }
            AstNode n = self.node("Binary", opt, op)
            n.add(left)
            n.add(self.parseAdd())
            left = n
        }
        return left
    }

    AstNode parseAdd() {
        AstNode left = self.parseMul()
        while !self.hasError() && (self.at("+") || self.at("-")) {
            Token op = self.advance()
            AstNode n = self.node("Binary", op.text, op)
            n.add(left)
            n.add(self.parseMul())
            left = n
        }
        return left
    }

    AstNode parseMul() {
        AstNode left = self.parseCast()
        while !self.hasError() && (self.at("*") || self.at("/") || self.at("%")) {
            Token op = self.advance()
            AstNode n = self.node("Binary", op.text, op)
            n.add(left)
            n.add(self.parseCast())
            left = n
        }
        return left
    }

    AstNode parseCast() {
        AstNode left = self.parsePrimary()
        while !self.hasError() && (self.at("as") || self.at("is")) {
            Token op = self.advance()
            String ty = self.parseType()
            AstNode n = self.node("Cast", ty, op)
            if op.text == "is" {
                n.kind = "Is"
            }
            n.add(left)
            left = n
        }
        return left
    }

    Bool hasCall(AstNode n) {
        if n.kind == "Call" || n.kind == "MethodCall" {
            return true
        }
        if n.kind == "Member" && n.kids.length() > 0 {
            return self.hasCall(n.kids.get(0))
        }
        return false
    }

    String memberPath(AstNode n) {
        if n.kind == "Name" {
            return n.text
        }
        if n.kind == "Member" && n.kids.length() > 0 {
            return self.memberPath(n.kids.get(0)) + "." + n.text
        }
        return n.text
    }

    String quoted(String s) {
        return "\"" + s + "\""
    }

    AstNode parseInterpolation(Token t) {
        String raw = t.text
        if raw.length() >= 2 && raw.substring(0, 1) == "\"" && raw.substring(raw.length() - 1, 1) == "\"" {
            raw = raw.substring(1, raw.length() - 2)
        }
        AstNode result = new AstNode("String", self.quoted(""), t.line, t.col)
        String seg = ""
        Int i = 0
        while i < raw.length() {
            String c = raw.substring(i, 1)
            if c == "{" {
                if seg != "" {
                    AstNode lit = new AstNode("String", self.quoted(seg), t.line, t.col)
                    AstNode bin = new AstNode("Binary", "+", t.line, t.col)
                    bin.add(result)
                    bin.add(lit)
                    result = bin
                    seg = ""
                }
                Int depth = 1
                Int j = i + 1
                while j < raw.length() && depth > 0 {
                    String d = raw.substring(j, 1)
                    if d == "{" {
                        depth = depth + 1
                    } else if d == "}" {
                        depth = depth - 1
                    }
                    if depth > 0 {
                        j = j + 1
                    }
                }
                if j < raw.length() {
                    String exprText = raw.substring(i + 1, j - i - 1)
                    Parser ep = new Parser(lex(exprText))
                    AstNode ex = ep.parseExpr()
                    AstNode strCall = new AstNode("Call", "str", t.line, t.col)
                    strCall.add(ex)
                    AstNode bin = new AstNode("Binary", "+", t.line, t.col)
                    bin.add(result)
                    bin.add(strCall)
                    result = bin
                    i = j
                }
            } else {
                seg = seg + c
            }
            i = i + 1
        }
        if seg != "" {
            AstNode lit = new AstNode("String", self.quoted(seg), t.line, t.col)
            AstNode bin = new AstNode("Binary", "+", t.line, t.col)
            bin.add(result)
            bin.add(lit)
            result = bin
        }
        return result
    }

    Bool looksLikeLambda() {
        if !self.at("(") {
            return false
        }
        Int depth = 0
        Int j = 0
        while true {
            Token t = self.look(j)
            if t.kind == "eof" {
                return false
            }
            if t.text == "(" {
                depth = depth + 1
            } else if t.text == ")" {
                depth = depth - 1
                if depth == 0 {
                    return self.look(j + 1).text == "->"
                }
            }
            j = j + 1
        }
        return false
    }

    AstNode parseLambda() {
        Token t = self.peek()
        AstNode n = self.node("Lambda", "", t)
        self.expect("(")
        if !self.at(")") {
            while !self.hasError() {
                if self.at("final") {
                    self.advance()
                }
                List<AstNode> parms = self.parseAnnotations()
                String pt = self.parseType()
                if !self.kind("ident") {
                    self.fail("expected lambda parameter name")
                    break
                }
                Token pn = self.advance()
                AstNode prm = new AstNode("Param", pt + " " + pn.text, pn.line, pn.col)
                self.attachAnnotations(prm, parms)
                n.add(prm)
                if !self.eat(",") {
                    break
                }
            }
        }
        self.expect(")")
        self.expect("->")
        if self.at("{") {
            n.add(self.parseBlock())
        } else {
            AstNode b = self.node("Block", "", self.peek())
            AstNode r = self.node("Return", "", self.peek())
            r.add(self.parseExpr())
            b.add(r)
            n.add(b)
        }
        return n
    }

    AstNode parsePrimary() {
        Token t = self.peek()
        if self.kind("error") {
            self.fail(t.text)
            return self.node("error", t.text, t)
        }
        if self.kind("int") {
            self.advance()
            return self.node("Int", t.text, t)
        }
        if self.kind("long") {
            self.advance()
            return self.node("Long", t.text, t)
        }
        if self.kind("double") {
            self.advance()
            return self.node("Double", t.text, t)
        }
        if self.kind("string") {
            self.advance()
            AstNode n = self.node("String", t.text, t)
            while self.at(".") && (self.look(1).kind == "ident" || self.look(1).kind == "kw") {
                self.advance()
                Token m = self.advance()
                AstNode mc = self.node("MethodCall", m.text, t)
                mc.add(n)
                if self.eat("(") {
                    if !self.at(")") {
                        while !self.hasError() {
                            mc.add(self.parseExpr())
                            if !self.eat(",") {
                                break
                            }
                        }
                    }
                    self.expect(")")
                }
                n = mc
            }
            return n
        }
        if self.kind("interp") {
            self.advance()
            return self.parseInterpolation(t)
        }
        if self.kind("kw") && t.text == "null" {
            self.advance()
            return self.node("Null", "", t)
        }
        if self.kind("char") {
            self.advance()
            return self.node("Char", t.text, t)
        }
        if self.kind("kw") && (t.text == "true" || t.text == "false") {
            self.advance()
            return self.node("Bool", t.text, t)
        }
        if self.at("(") && self.looksLikeLambda() {
            return self.parseLambda()
        }
        if self.at("(") {
            self.advance()
            AstNode n = self.parseExpr()
            self.expect(")")
            return n
        }
        if self.at("-") || self.at("!") {
            Token op = self.advance()
            AstNode n = self.node("Unary", op.text, op)
            n.add(self.parsePrimary())
            return n
        }
        if self.kind("kw") && t.text == "try" {
            self.advance()
            AstNode n = self.node("Try", "", t)
            n.add(self.parseExpr())
            return n
        }
        if self.at("[") {
            self.advance()
            Token after = self.look(0)
            Token colon = self.look(1)
            if after.text == ":" && colon.text == "]" {
                self.advance()
                self.advance()
                return self.node("MapLit", "", t)
            }
            if after.kind == "string" && colon.text == ":" {
                AstNode m = self.node("MapLit", "", t)
                while !self.hasError() {
                    Token k = self.peek()
                    if k.kind != "string" {
                        self.fail("map key must be String")
                        break
                    }
                    self.advance()
                    m.add(self.node("String", k.text, k))
                    self.expect(":")
                    m.add(self.parseExpr())
                    if !self.eat(",") {
                        break
                    }
                }
                self.expect("]")
                return m
            }
            AstNode n = self.node("ArrayLit", "", t)
            if !self.at("]") {
                while !self.hasError() {
                    n.add(self.parseExpr())
                    if !self.eat(",") {
                        break
                    }
                }
            }
            self.expect("]")
            return n
        }
        if self.kind("kw") && t.text == "new" {
            self.advance()
            String ty = self.parseNewType()
            AstNode n = self.node("New", ty, t)
            if self.eat("(") {
                if !self.at(")") {
                    while !self.hasError() {
                        n.add(self.parseExpr())
                        if !self.eat(",") {
                            break
                        }
                    }
                }
                self.expect(")")
            }
            return n
        }
        if self.kind("ident") || self.kind("kw") {
            self.advance()
            AstNode n = self.node("Name", t.text, t)
            while !self.hasError() {
                if self.at("<") && self.looksLikeTypeArgs() {
                    Token gt = self.peek()
                    String targs = self.parseTypeArgsText()
                    AstNode call = new AstNode("None", "", t.line, t.col)
                    if n.kind == "Member" {
                        call = self.node("MethodCall", n.text, t)
                        call.add(n.kids.get(0))
                    } else {
                        call = self.node("GenericCall", n.text, t)
                    }
                    call.add(self.node("TypeArgs", targs, gt))
                    self.expect("(")
                    if !self.at(")") {
                        while !self.hasError() {
                            call.add(self.parseExpr())
                            if !self.eat(",") {
                                break
                            }
                        }
                    }
                    self.expect(")")
                    n = call
                } else if self.eat("(") {
                    if n.kind == "Member" {
                        AstNode recv = n.kids.get(0)
                        if self.hasCall(recv) {
                            AstNode call = self.node("MethodCall", n.text, t)
                            call.add(recv)
                            if !self.at(")") {
                                while !self.hasError() {
                                    call.add(self.parseExpr())
                                    if !self.eat(",") {
                                        break
                                    }
                                }
                            }
                            self.expect(")")
                            n = call
                        } else {
                            String cname = self.memberPath(n)
                            AstNode call = self.node("Call", cname, t)
                            if !self.at(")") {
                                while !self.hasError() {
                                    call.add(self.parseExpr())
                                    if !self.eat(",") {
                                        break
                                    }
                                }
                            }
                            self.expect(")")
                            n = call
                        }
                    } else {
                        AstNode call = self.node("Call", t.text, t)
                        if !self.at(")") {
                            while !self.hasError() {
                                call.add(self.parseExpr())
                                if !self.eat(",") {
                                    break
                                }
                            }
                        }
                        self.expect(")")
                        n = call
                    }
                } else if self.eat(".") {
                    if !self.kind("ident") && !self.kind("kw") {
                        self.fail("expected member name")
                        return n
                    }
                    Token m = self.advance()
                    AstNode mem = self.node("Member", m.text, t)
                    mem.add(n)
                    n = mem
                } else if self.eat("[") {
                    AstNode idx = self.node("Index", "", t)
                    idx.add(n)
                    idx.add(self.parseExpr())
                    self.expect("]")
                    n = idx
                } else {
                    break
                }
            }
            return n
        }
        self.fail("expected expression")
        return self.node("error", t.text, t)
    }
}


class Mono {
    final AstNode program
    final List<String> scopeNames
    final List<String> scopeTypes
    final List<String> usedMethodTypes
    final List<String> usedMethodNames
    final List<String> wildcardMethods
    final List<String> gmClasses
    final List<String> gmMethods
    final List<Int> gmStatic

    Mono(AstNode p) {
        self.program = p
        self.scopeNames = []
        self.scopeTypes = []
        self.usedMethodTypes = []
        self.usedMethodNames = []
        self.wildcardMethods = []
        self.gmClasses = []
        self.gmMethods = []
        self.gmStatic = []
    }

    Bool isGenericMethod(String className, String methodName) {
        Int i = 0
        while i < self.gmClasses.length() {
            if self.gmClasses.get(i) == className && self.gmMethods.get(i) == methodName { return true }
            i = i + 1
        }
        return false
    }

    Bool isGenericMethodStatic(String className, String methodName) {
        Int i = 0
        while i < self.gmClasses.length() {
            if self.gmClasses.get(i) == className && self.gmMethods.get(i) == methodName { return self.gmStatic.get(i) != 0 }
            i = i + 1
        }
        return false
    }

    Bool hasTypeParams(AstNode n) {
        Int i = 0
        while i < n.kids.length() {
            if n.kids.get(i).kind == "TypeParams" {
                return true
            }
            i = i + 1
        }
        return false
    }

    List<String> typeParams(AstNode fn) {
        List<String> res = []
        Int i = 0
        while i < fn.kids.length() {
            AstNode k = fn.kids.get(i)
            if k.kind == "TypeParams" {
                Int j = 0
                while j < k.kids.length() {
                    if k.kids.get(j).kind == "TypeParam" {
                        res.push(k.kids.get(j).text)
                    }
                    j = j + 1
                }
            }
            i = i + 1
        }
        return res
    }

    Bool hasGenericSyntax(String ty) {
        return ty.indexOf("<") > 0 && ty.substring(ty.length() - 1, 1) == ">"
    }

    String genericBase(String ty) {
        Int p = ty.indexOf("<")
        if p > 0 {
            return ty.substring(0, p)
        }
        return ty
    }

    List<String> genericArgsOf(String ty) {
        Int p = ty.indexOf("<")
        if p <= 0 || ty.substring(ty.length() - 1, 1) != ">" {
            List<String> empty = []
            return empty
        }
        return splitTop(ty.substring(p + 1, ty.length() - p - 2))
    }

    String joinTypeArgs(List<String> args) {
        String out = ""
        Int i = 0
        while i < args.length() {
            if out != "" {
                out = out + ","
            }
            out = out + args.get(i).trim()
            i = i + 1
        }
        return out
    }

    String instanceName(String cname, List<String> args) {
        return cname + "<" + self.joinTypeArgs(args) + ">"
    }

    Bool identChar(String c) {
        String alphabet = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz_"
        return alphabet.indexOf(c) >= 0
    }

    String subst(String text, String from, String to) {
        String res = ""
        Int i = 0
        while i < text.length() {
            if i + from.length() <= text.length() && text.substring(i, from.length()) == from {
                Bool leftOk = true
                Bool rightOk = true
                if i > 0 {
                    String ch = text.substring(i - 1, 1)
                    if self.identChar(ch) {
                        leftOk = false
                    }
                }
                if i + from.length() < text.length() {
                    String ch = text.substring(i + from.length(), 1)
                    if self.identChar(ch) {
                        rightOk = false
                    }
                }
                if leftOk && rightOk {
                    res = res + to
                    i = i + from.length()
                } else {
                    res = res + text.substring(i, 1)
                    i = i + 1
                }
            } else {
                res = res + text.substring(i, 1)
                i = i + 1
            }
        }
        return res
    }

    String substAll(String text, List<String> names, List<String> args) {
        String res = text
        Int i = 0
        while i < names.length() {
            res = self.subst(res, names.get(i), args.get(i))
            i = i + 1
        }
        return res
    }

    String mangle(String ty) {
        String res = ""
        Int i = 0
        while i < ty.length() {
            String c = ty.substring(i, 1)
            if c == " " || c == "\t" {
                i = i + 1
                continue
            }
            if self.identChar(c) {
                res = res + c
            } else {
                res = res + "_"
            }
            i = i + 1
        }
        return res
    }

    Bool isDataEnum(String name) {
        Int i = 0
        while i < self.program.kids.length() {
            AstNode n = self.program.kids.get(i)
            if n.kind == "Enum" && n.text == name {
                Int j = 0
                while j < n.kids.length() {
                    if n.kids.get(j).kind == "Data" {
                        return true
                    }
                    j = j + 1
                }
            }
            i = i + 1
        }
        return false
    }

    AstNode findClass(String name) {
        Int i = 0
        while i < self.program.kids.length() {
            AstNode n = self.program.kids.get(i)
            if ((n.kind == "Class" || n.kind == "Struct") && n.text == name) ||
               (n.kind == "Enum" && n.text == name && self.isDataEnum(name)) {
                return n
            }
            i = i + 1
        }
        return new AstNode("None", "", 1, 1)
    }

    // 泛型声明与 1.x 固定声明可同名共存（如 Pair）。实例化只认带类型参数的
    // 声明，避免固定 Pair 挡在泛型 Pair<A,B> 前面。
    AstNode findGenericClass(String name) {
        Int i = 0
        while i < self.program.kids.length() {
            AstNode n = self.program.kids.get(i)
            if (n.kind == "Class" || n.kind == "Struct") && n.text == name && self.hasTypeParams(n) {
                return n
            }
            i = i + 1
        }
        return new AstNode("None", "", 1, 1)
    }

    List<String> splitArgs(String text) {
        List<String> res = []
        String cur = ""
        Int depth = 0
        Int i = 0
        while i < text.length() {
            String c = text.substring(i, 1)
            if c == "<" {
                depth = depth + 1
            } else if c == ">" {
                depth = depth - 1
            }
            if c == "," && depth == 0 {
                res.push(cur)
                cur = ""
            } else {
                cur = cur + c
            }
            i = i + 1
        }
        if cur != "" {
            res.push(cur)
        }
        return res
    }

    String retTypeText(AstNode m) {
        Int i = 0
        while i < m.kids.length() {
            if m.kids.get(i).kind == "Ret" { return m.kids.get(i).text }
            i = i + 1
        }
        return "Unit"
    }

    Bool safeInstanceMethod(String name) {
        return name == "length" || name == "get"
    }

    Bool methodRecursive(AstNode m, String base) {
        String rt = self.retTypeText(m)
        return rt == base || rt.indexOf(base + "<") >= 0
    }

    String instantiateClass(String cname, List<String> args) {
        AstNode cls = self.findGenericClass(cname)
        if cls.kind == "None" || !self.hasTypeParams(cls) {
            return cname
        }
        List<String> names = self.typeParams(cls)
        if names.length() != args.length() {
            return cname
        }
        String suffix = ""
        Int i = 0
        while i < args.length() {
            if suffix != "" {
                suffix = suffix + "_"
            }
            suffix = suffix + self.mangle(args.get(i).trim())
            i = i + 1
        }
        String sname = cname + "__" + suffix
        if self.findClass(sname).kind != "None" {
            return sname
        }
        String iname = self.instanceName(cname, args)
        AstNode clone = new AstNode(cls.kind, sname, cls.line, cls.col)
        clone.isFinalField = cls.isFinalField
        clone.packageName = cls.packageName
        clone.resolvedAnnotationName = cls.resolvedAnnotationName
        clone.annotationError = cls.annotationError
        clone.typeAnnotations = cls.typeAnnotations
        i = 0
        while i < cls.annotations.length() {
            clone.annotate(cls.annotations.get(i))
            i = i + 1
        }
        List<String> reachable = self.reachableMethods(cls, iname, sname)
        i = 0
        while i < cls.kids.length() {
            AstNode member = cls.kids.get(i)
            Bool skip = false
            if member.kind == "TypeParams" {
                skip = true
            }
            if member.kind == "Method" && !self.methodIsStatic(member) &&
               !self.listHas(reachable, member.text) &&
               !(cname == "Seq" && self.safeInstanceMethod(member.text)) {
                skip = true
            }
            if !skip {
                clone.add(self.cloneSubst(member, names, args))
            }
            i = i + 1
        }
        self.instantiateNestedTypes(clone)
        self.program.add(clone)
        return sname
    }

    Void instantiateNestedTypes(AstNode cls) {
        Int i = 0
        while i < cls.kids.length() {
            AstNode k = cls.kids.get(i)
            if k.kind == "Field" || k.kind == "Base" || k.kind == "Implements" {
                k.text = self.rewriteType(k.text)
            }
            i = i + 1
        }
    }

    String readAngleType(String text, Int start) {
        Int depth = 0
        Int i = start
        while i < text.length() {
            String c = text.substring(i, 1)
            if c == "<" {
                depth = depth + 1
            } else if c == ">" {
                depth = depth - 1
                if depth == 0 {
                    return text.substring(start, i - start + 1)
                }
            }
            i = i + 1
        }
        return ""
    }

    Void instantiateEntryForMap(String ty) {
        Int m = ty.indexOf("Map<")
        if m < 0 {
            return
        }
        String mty = self.readAngleType(ty, m)
        if mty.length() < 6 {
            return
        }
        String inner = mty.substring(4, mty.length() - 5)
        List<String> parts = self.splitArgs(inner)
        if parts.length() < 2 {
            return
        }
        String keyTy = parts.get(0).trim()
        String valTy = parts.get(1).trim()
        if (keyTy == "String" && valTy == "Int") || (keyTy == "Int" && valTy == "Int") {
            return
        }
        AstNode ec = self.findClass("Entry")
        if ec.kind == "None" || !self.hasTypeParams(ec) {
            return
        }
        List<String> entryArgs = []
        entryArgs.push(keyTy)
        entryArgs.push(valTy)
        self.instantiateClass("Entry", entryArgs)
    }

    String rewriteType(String ty) {
        String res = ty
        Bool changed = true
        while changed {
            changed = false
            Int bestP = -1
            AstNode bestCls = new AstNode("None", "", 1, 1)
            Int ci = 0
            while ci < self.program.kids.length() {
                AstNode cls = self.program.kids.get(ci)
                if (cls.kind == "Class" || cls.kind == "Struct") && self.hasTypeParams(cls) && self.typeParams(cls).length() > 0 {
                    Int p = res.indexOf(cls.text + "<")
                    if p >= 0 && (bestP < 0 || p < bestP) {
                        bestP = p
                        bestCls = cls
                    }
                }
                ci = ci + 1
            }
            if bestP >= 0 && bestCls.kind != "None" {
                String needle = bestCls.text + "<"
                Int depth = 0
                Int j = bestP + bestCls.text.length()
                Int end = -1
                while j < res.length() {
                    String c = res.substring(j, 1)
                    if c == "<" {
                        depth = depth + 1
                    } else if c == ">" {
                        depth = depth - 1
                        if depth == 0 {
                            end = j
                            break
                        }
                    }
                    j = j + 1
                }
                if end > bestP {
                    String inner = res.substring(bestP + needle.length(), end - bestP - needle.length())
                    String sname = self.instantiateClass(bestCls.text, self.splitArgs(inner))
                    res = res.substring(0, bestP) + sname + res.substring(end + 1, res.length() - end - 1)
                    changed = true
                }
            }
        }
        self.instantiateEntryForMap(res)
        return res
    }

    AstNode cloneSubst(AstNode n, List<String> names, List<String> args) {
        String text = n.text
        if n.kind == "Ret" || n.kind == "Param" || n.kind == "Field" || n.kind == "Local" ||
           n.kind == "New" || n.kind == "TypeArgs" || n.kind == "Base" || n.kind == "Implements" {
            text = self.substAll(text, names, args)
        }
        AstNode c = new AstNode(n.kind, text, n.line, n.col)
        c.isFinalField = n.isFinalField
        c.packageName = n.packageName
        c.resolvedAnnotationName = n.resolvedAnnotationName
        c.annotationError = n.annotationError
        c.typeAnnotations = n.typeAnnotations
        Int ai = 0
        while ai < n.annotations.length() {
            c.annotate(n.annotations.get(ai))
            ai = ai + 1
        }
        Int i = 0
        while i < n.kids.length() {
            if n.kids.get(i).kind != "TypeParams" {
                c.add(self.cloneSubst(n.kids.get(i), names, args))
            }
            i = i + 1
        }
        return c
    }

    AstNode findGeneric(String name) {
        Int i = 0
        while i < self.program.kids.length() {
            AstNode n = self.program.kids.get(i)
            if n.kind == "Func" && n.text == name && self.hasTypeParams(n) {
                return n
            }
            i = i + 1
        }
        return new AstNode("None", "", 1, 1)
    }

    Bool hasFunc(String name) {
        Int i = 0
        while i < self.program.kids.length() {
            AstNode n = self.program.kids.get(i)
            if n.kind == "Func" && n.text == name {
                return true
            }
            i = i + 1
        }
        return false
    }

    String specialize(AstNode fn, List<String> args) {
        List<String> names = self.typeParams(fn)
        if names.length() != args.length() {
            return ""
        }
        String suffix = ""
        Int i = 0
        while i < args.length() {
            if suffix != "" {
                suffix = suffix + "_"
            }
            suffix = suffix + self.mangle(args.get(i))
            i = i + 1
        }
        String sname = fn.text + "__" + suffix
        if self.hasFunc(sname) {
            return sname
        }
        AstNode clone = new AstNode("Func", sname, fn.line, fn.col)
        clone.isFinalField = fn.isFinalField
        clone.packageName = fn.packageName
        clone.resolvedAnnotationName = fn.resolvedAnnotationName
        clone.annotationError = fn.annotationError
        clone.typeAnnotations = fn.typeAnnotations
        i = 0
        while i < fn.annotations.length() {
            clone.annotate(fn.annotations.get(i))
            i = i + 1
        }
        i = 0
        while i < fn.kids.length() {
            if fn.kids.get(i).kind != "TypeParams" {
                clone.add(self.cloneSubst(fn.kids.get(i), names, args))
            }
            i = i + 1
        }
        self.program.add(clone)
        return sname
    }

    String argType(AstNode n) {
        if n.kind == "Int" {
            return "Int"
        }
        if n.kind == "Long" {
            return "Long"
        }
        if n.kind == "Double" {
            return "Double"
        }
        if n.kind == "String" {
            return "String"
        }
        if n.kind == "Null" {
            return "Null"
        }
        if n.kind == "Bool" {
            return "Bool"
        }
        if n.kind == "Char" {
            return "Char"
        }
        if n.kind == "Name" {
            Int i = self.scopeNames.length() - 1
            while i >= 0 {
                if self.scopeNames.get(i) == n.text {
                    return self.scopeTypes.get(i)
                }
                i = i - 1
            }
        }
        if n.kind == "ArrayLit" && n.kids.length() > 0 {
            String et = self.argType(n.kids.get(0))
            if et != "Any" {
                return "List<" + et + ">"
            }
        }
        if n.kind == "New" {
            return n.text
        }
        if n.kind == "Call" {
            Int ci = 0
            while ci < self.program.kids.length() {
                AstNode cf = self.program.kids.get(ci)
                if cf.kind == "Func" && cf.text == n.text {
                    Int ri = 0
                    while ri < cf.kids.length() {
                        if cf.kids.get(ri).kind == "Ret" {
                            return cf.kids.get(ri).text
                        }
                        ri = ri + 1
                    }
                }
                ci = ci + 1
            }
        }
        return "Any"
    }

    Void addScope(String name, String ty) {
        self.scopeNames.push(name)
        self.scopeTypes.push(ty)
    }

    Void collectScope(AstNode n) {
        if n.kind == "Param" || n.kind == "Local" {
            String text = n.text
            Int splitAt = -1
            Int si = 0
            while si < text.length() {
                if text.substring(si, 1) == " " {
                    splitAt = si
                }
                si = si + 1
            }
            if splitAt > 0 && splitAt + 1 < text.length() {
                self.addScope(text.substring(splitAt + 1, text.length() - splitAt - 1),
                              text.substring(0, splitAt))
            }
        }
        Int i = 0
        while i < n.kids.length() {
            self.collectScope(n.kids.get(i))
            i = i + 1
        }
    }

    Void collectDeclTypes(AstNode n, List<String> names, List<String> types) {
        if n.kind == "Param" || n.kind == "Local" || n.kind == "Field" {
            String text = n.text
            Int splitAt = -1
            Int i = 0
            while i < text.length() {
                if text.substring(i, 1) == " " {
                    splitAt = i
                }
                i = i + 1
            }
            if splitAt > 0 && splitAt + 1 < text.length() {
                names.push(text.substring(splitAt + 1, text.length() - splitAt - 1))
                types.push(text.substring(0, splitAt))
            }
        }
        Int j = 0
        while j < n.kids.length() {
            self.collectDeclTypes(n.kids.get(j), names, types)
            j = j + 1
        }
    }

    String declaredType(List<String> names, List<String> types, String name) {
        Int i = names.length() - 1
        while i >= 0 {
            if names.get(i) == name {
                return types.get(i)
            }
            i = i - 1
        }
        return ""
    }

    Bool sameClassType(String ty, AstNode cls) {
        return ty == cls.text || ty.startsWith(cls.text + "<")
    }

    Void collectClassCalls(AstNode n, AstNode cls, List<String> names, List<String> types, List<String> out) {
        if n.kind == "MethodCall" && n.kids.length() > 0 {
            AstNode recv = n.kids.get(0)
            if recv.kind == "Name" {
                String rt = ""
                if recv.text == "self" {
                    rt = cls.text
                } else {
                    rt = self.declaredType(names, types, recv.text)
                }
                if self.sameClassType(rt, cls) && !self.listHas(out, n.text) {
                    out.push(n.text)
                }
            }
        }
        if n.kind == "Call" {
            Int dot = lastDot(n.text)
            if dot > 0 {
                String recv = n.text.substring(0, dot)
                String mth = n.text.substring(dot + 1, n.text.length() - dot - 1)
                String rt = ""
                if recv == "self" {
                    rt = cls.text
                } else {
                    rt = self.declaredType(names, types, recv)
                }
                if self.sameClassType(rt, cls) && !self.listHas(out, mth) {
                    out.push(mth)
                }
            }
        }
        Int i = 0
        while i < n.kids.length() {
            self.collectClassCalls(n.kids.get(i), cls, names, types, out)
            i = i + 1
        }
    }

    Bool listHas(List<String> items, String value) {
        Int i = 0
        while i < items.length() {
            if items.get(i) == value {
                return true
            }
            i = i + 1
        }
        return false
    }

    String mangledTypeName(String ty) {
        if !self.hasGenericSyntax(ty) {
            return ty
        }
        String base = self.genericBase(ty)
        List<String> args = self.genericArgsOf(ty)
        String suffix = ""
        Int i = 0
        while i < args.length() {
            if suffix != "" {
                suffix = suffix + "_"
            }
            suffix = suffix + self.mangle(args.get(i).trim())
            i = i + 1
        }
        return base + "__" + suffix
    }

    // Recursive generic shapes such as Seq<T>.chunk -> Seq<List<T>> make
    // "clone every method of every instance" an infinite type family.  Keep
    // only methods reachable from source calls (plus self/same-class calls)
    // for each instantiation; fields, constructors, and static methods stay.
    // 判断 usedType 模板是否适用于 iname：泛型参数位置视为通配，具体实参必须相等。
    Bool typeTemplateMatches(String usedType, String iname) {
        if self.genericBase(usedType) != self.genericBase(iname) {
            return false
        }
        List<String> usedArgs = self.genericArgsOf(usedType)
        List<String> actualArgs = self.genericArgsOf(iname)
        if usedArgs.length() != actualArgs.length() {
            return false
        }
        List<String> params = []
        AstNode gc = self.findGenericClass(self.genericBase(usedType))
        if gc.kind != "None" {
            params = self.typeParams(gc)
        }
        Int i = 0
        while i < usedArgs.length() {
            String ua = usedArgs.get(i).trim()
            String aa = actualArgs.get(i).trim()
            Bool wildcard = false
            Int pi = 0
            while pi < params.length() {
                if params.get(pi) == ua { wildcard = true }
                pi = pi + 1
            }
            if !wildcard && ua != aa {
                return false
            }
            i = i + 1
        }
        return true
    }

    List<String> reachableMethods(AstNode cls, String iname, String sname) {
        List<String> out = []
        Int i = 0
        while i < self.usedMethodTypes.length() {
            String usedType = self.usedMethodTypes.get(i)
            Bool sameFamily = usedType == iname || self.mangledTypeName(usedType) == sname
            if !sameFamily && self.hasGenericSyntax(iname) && self.hasGenericSyntax(usedType) {
                sameFamily = self.typeTemplateMatches(usedType, iname)
            }
            if sameFamily && !self.listHas(out, self.usedMethodNames.get(i)) {
                out.push(self.usedMethodNames.get(i))
            }
            i = i + 1
        }
        i = 0
        while i < cls.kids.length() {
            if cls.kids.get(i).kind == "Ctor" {
                List<String> cnames = []
                List<String> ctypes = []
                self.collectDeclTypes(cls.kids.get(i), cnames, ctypes)
                self.collectClassCalls(cls.kids.get(i), cls, cnames, ctypes, out)
            }
            i = i + 1
        }
        Bool changed = true
        while changed {
            changed = false
            i = 0
            while i < cls.kids.length() {
                AstNode m = cls.kids.get(i)
                if m.kind == "Method" && self.listHas(out, m.text) {
                    List<String> mnames = []
                    List<String> mtypes = []
                    self.collectDeclTypes(m, mnames, mtypes)
                    List<String> calls = []
                    self.collectClassCalls(m, cls, mnames, mtypes, calls)
                    Int ci = 0
                    while ci < calls.length() {
                        if !self.listHas(out, calls.get(ci)) {
                            out.push(calls.get(ci))
                            changed = true
                        }
                        ci = ci + 1
                    }
                }
                i = i + 1
            }
        }
        return out
    }

    Bool methodIsStatic(AstNode m) {
        Int i = 0
        while i < m.kids.length() {
            if m.kids.get(i).kind == "Static" {
                return true
            }
            i = i + 1
        }
        return false
    }

    Void collectUsedIn(AstNode fn) {
        Int mark = self.scopeNames.length()
        self.collectScope(fn)
        self.scanUsed(fn)
        while self.scopeNames.length() > mark {
            self.scopeNames.remove(self.scopeNames.length() - 1)
            self.scopeTypes.remove(self.scopeTypes.length() - 1)
        }
    }

    Void scanUsed(AstNode n) {
        if n.kind == "MethodCall" && n.kids.length() > 0 {
            AstNode recvNode = n.kids.get(0)
            Bool selfReceiver = recvNode.kind == "Name" && recvNode.text == "self"
            String recv = self.simpleExprType(recvNode)
            if !selfReceiver && recv != "Any" {
                self.usedMethodTypes.push(recv)
                self.usedMethodNames.push(n.text)
            }
        }
        if n.kind == "Call" {
            Int dot = lastDot(n.text)
            if dot > 0 {
                String recv = n.text.substring(0, dot)
                String mth = n.text.substring(dot + 1, n.text.length() - dot - 1)
                Bool selfReceiver = recv == "self"
                String rt = self.pathTypeOf(recv)
                if !selfReceiver && rt != "Any" {
                    self.usedMethodTypes.push(rt)
                    self.usedMethodNames.push(mth)
                }
            }
        }
        Int i = 0
        while i < n.kids.length() {
            self.scanUsed(n.kids.get(i))
            i = i + 1
        }
    }

    Void collectUsedMethods() {
        Int i = 0
        while i < self.program.kids.length() {
            AstNode n = self.program.kids.get(i)
            if n.kind == "Func" {
                self.collectUsedIn(n)
            }
            if n.kind == "Class" || n.kind == "Struct" || n.kind == "Enum" {
                Int j = 0
                while j < n.kids.length() {
                    AstNode k = n.kids.get(j)
                    if k.kind == "Method" || k.kind == "Ctor" {
                        Bool pushedSelf = false
                        if k.kind == "Method" && !self.methodIsStatic(k) {
                            String selfTy = n.text
                            if self.hasTypeParams(n) {
                                selfTy = n.text + "<" + self.joinTypeArgs(self.typeParams(n)) + ">"
                            }
                            self.scopeNames.push("self")
                            self.scopeTypes.push(selfTy)
                            pushedSelf = true
                        }
                        self.collectUsedIn(k)
                        if pushedSelf {
                            self.scopeNames.remove(self.scopeNames.length() - 1)
                            self.scopeTypes.remove(self.scopeTypes.length() - 1)
                        }
                    }
                    j = j + 1
                }
            }
            i = i + 1
        }
    }

    String methodReturnType(String recvType, String mth) {
        if recvType.startsWith("Result<") {
            String inner = recvType.substring(7, recvType.length() - 8)
            List<String> parts = splitTop(inner)
            if mth == "value" && parts.length() >= 1 { return parts.get(0).trim() }
            if mth == "error" && parts.length() >= 2 { return parts.get(1).trim() }
            if mth == "isOk" || mth == "isErr" { return "Bool" }
            return "Any"
        }
        if recvType.startsWith("List<") {
            String elem = recvType.substring(5, recvType.length() - 6)
            if mth == "length" { return "Int" }
            if mth == "get" { return elem }
            if mth == "tryGet" { return "Result<" + elem + ",Error>" }
            if mth == "isEmpty" { return "Bool" }
            if mth == "copy" { return recvType }
            if mth == "clear" { return "Unit" }
            return "Any"
        }
        if recvType.startsWith("Map<") {
            String inner = recvType.substring(4, recvType.length() - 5)
            List<String> parts = splitTop(inner)
            if parts.length() < 2 { return "Any" }
            String key = parts.get(0).trim()
            String val = parts.get(1).trim()
            if mth == "length" { return "Int" }
            if mth == "has" || mth == "put" || mth == "remove" { return "Bool" }
            if mth == "getOr" || mth == "removeOr" { return val }
            if mth == "tryGet" { return "Result<" + val + ",Error>" }
            if mth == "keys" { return "List<" + key + ">" }
            if mth == "values" { return "List<" + val + ">" }
            if mth == "entries" {
                if key == "String" && val == "Int" { return "List<Pair>" }
                if key == "Int" && val == "Int" { return "List<IntPair>" }
                return "List<Entry__" + self.mangle(key) + "_" + self.mangle(val) + ">"
            }
            if mth == "clear" { return "Unit" }
            return "Any"
        }
        if recvType.startsWith("Set<") {
            String elem = recvType.substring(4, recvType.length() - 5)
            if mth == "length" { return "Int" }
            if mth == "has" || mth == "add" || mth == "remove" { return "Bool" }
            if mth == "clear" { return "Unit" }
            return "Any"
        }
        if self.hasGenericSyntax(recvType) {
            String base = self.genericBase(recvType)
            AstNode gc = self.findGenericClass(base)
            if gc.kind != "None" {
                List<String> gnames = self.typeParams(gc)
                List<String> gargs = self.genericArgsOf(recvType)
                if gnames.length() == gargs.length() {
                    Int gi = 0
                    while gi < gc.kids.length() {
                        AstNode gm = gc.kids.get(gi)
                        if gm.kind == "Method" && gm.text == mth {
                            Int gr = 0
                            while gr < gm.kids.length() {
                                if gm.kids.get(gr).kind == "Ret" {
                                    return self.substAll(gm.kids.get(gr).text, gnames, gargs)
                                }
                                gr = gr + 1
                            }
                        }
                        gi = gi + 1
                    }
                }
            }
        }
        AstNode cls = self.findClass(recvType)
        if cls.kind != "None" {
            Int i = 0
            while i < cls.kids.length() {
                AstNode k = cls.kids.get(i)
                if (k.kind == "Method" || k.kind == "Func") && k.text == mth {
                    Int r = 0
                    while r < k.kids.length() {
                        if k.kids.get(r).kind == "Ret" { return k.kids.get(r).text }
                        r = r + 1
                    }
                }
                i = i + 1
            }
        }
        Int pi = 0
        while pi < self.program.kids.length() {
            AstNode pn = self.program.kids.get(pi)
            if pn.kind == "Protocol" && pn.text == recvType {
                Int j = 0
                while j < pn.kids.length() {
                    AstNode sig = pn.kids.get(j)
                    if (sig.kind == "Sig" || sig.kind == "Method") && sig.text == mth {
                        Int r = 0
                        while r < sig.kids.length() {
                            if sig.kids.get(r).kind == "Ret" { return sig.kids.get(r).text }
                            r = r + 1
                        }
                    }
                    j = j + 1
                }
            }
            pi = pi + 1
        }
        return "Any"
    }

    String fieldTypeOf(String recvType, String fname) {
        if self.hasGenericSyntax(recvType) {
            String base = self.genericBase(recvType)
            AstNode gc = self.findGenericClass(base)
            if gc.kind == "None" {
                return "Any"
            }
            List<String> names = self.typeParams(gc)
            List<String> args = self.genericArgsOf(recvType)
            if names.length() != args.length() {
                return "Any"
            }
            Int i = 0
            while i < gc.kids.length() {
                AstNode k = gc.kids.get(i)
                if k.kind == "Field" {
                    List<String> parts = k.text.split(" ")
                    if parts.length() >= 2 && parts.get(1) == fname {
                        return self.substAll(parts.get(0), names, args)
                    }
                }
                i = i + 1
            }
            return "Any"
        }
        AstNode cls = self.findClass(recvType)
        Int i = 0
        while i < cls.kids.length() {
            AstNode k = cls.kids.get(i)
            if k.kind == "Field" {
                List<String> parts = k.text.split(" ")
                if parts.length() >= 2 && parts.get(1) == fname {
                    return parts.get(0)
                }
            }
            i = i + 1
        }
        return "Any"
    }

    String pathTypeOf(String path) {
        List<String> parts = path.split(".")
        if parts.length() == 0 {
            return "Any"
        }
        String head = parts.get(0).trim()
        String current = "Any"
        Int i = self.scopeNames.length() - 1
        while i >= 0 {
            if self.scopeNames.get(i) == head { current = self.scopeTypes.get(i) }
            i = i - 1
        }
        if current == "Any" {
            AstNode gc = self.findGenericClass(head)
            AstNode c = self.findClass(head)
            if gc.kind != "None" { current = head }
            if c.kind != "None" { current = head }
        }
        Int pi = 1
        while pi < parts.length() && current != "Any" {
            current = self.fieldTypeOf(current, parts.get(pi).trim())
            pi = pi + 1
        }
        return current
    }

    String simpleExprType(AstNode n) {
        if n.kind == "Int" { return "Int" }
        if n.kind == "String" { return "String" }
        if n.kind == "Bool" { return "Bool" }
        if n.kind == "Double" { return "Double" }
        if n.kind == "Char" { return "Char" }
        if n.kind == "Null" { return "Null" }
        if n.kind == "New" { return n.text }
        if n.kind == "Name" {
            Int i = self.scopeNames.length() - 1
            while i >= 0 {
                if self.scopeNames.get(i) == n.text { return self.scopeTypes.get(i) }
                i = i - 1
            }
        }
        if n.kind == "Unary" && n.kids.length() > 0 { return self.simpleExprType(n.kids.get(0)) }
        if n.kind == "Binary" && n.kids.length() > 1 {
            String lt = self.simpleExprType(n.kids.get(0))
            String rt = self.simpleExprType(n.kids.get(1))
            if n.text == "==" || n.text == "!=" || n.text == "<" || n.text == "<=" || n.text == ">" || n.text == ">=" || n.text == "&&" || n.text == "||" { return "Bool" }
            if lt == "String" && rt == "String" { return "String" }
            if lt == "Double" || rt == "Double" || lt == "Float" || rt == "Float" { return "Double" }
            if lt == "Long" || rt == "Long" { return "Long" }
            if lt == "Int" && rt == "Int" { return "Int" }
        }
        if n.kind == "Member" && n.kids.length() > 0 {
            String recvType = self.simpleExprType(n.kids.get(0))
            if recvType != "Any" {
                String ft = self.fieldTypeOf(recvType, n.text)
                if ft != "Any" { return ft }
            }
            return "Any"
        }
        if n.kind == "MethodCall" {
            if n.kids.length() > 0 {
                String recvType = self.simpleExprType(n.kids.get(0))
                if recvType != "Any" {
                    String inferred = self.methodReturnType(recvType, n.text)
                    if inferred != "Any" { return inferred }
                }
            }
            if n.text == "describe" || n.text == "message" || n.text == "code" || n.text == "toString" { return "String" }
            if n.text == "kind" { return "ErrorKind" }
        }
        if n.kind == "Call" {
            if n.text == "str" { return "String" }
            Int dot = lastDot(n.text)
            if dot > 0 {
                String recv = n.text.substring(0, dot)
                String mth = n.text.substring(dot + 1, n.text.length() - dot - 1)
                if self.identChar(recv.substring(0, 1)) {
                    AstNode recvNode = new AstNode("Name", recv, n.line, n.col)
                    String recvType = self.simpleExprType(recvNode)
                    String inferred = self.methodReturnType(recvType, mth)
                    if inferred != "Any" { return inferred }
                }
                if mth == "describe" || mth == "message" || mth == "code" || mth == "toString" { return "String" }
                if mth == "kind" { return "ErrorKind" }
            }
            Int i = 0
            while i < self.program.kids.length() {
                AstNode fn = self.program.kids.get(i)
                if fn.kind == "Func" && fn.text == n.text {
                    Int r = 0
                    while r < fn.kids.length() {
                        if fn.kids.get(r).kind == "Ret" { return fn.kids.get(r).text }
                        r = r + 1
                    }
                }
                i = i + 1
            }
        }
        return "Any"
    }

    String inferLambdaReturn(AstNode lambda) {
        Int mark = self.scopeNames.length()
        Int i = 0
        while i < lambda.kids.length() {
            AstNode c = lambda.kids.get(i)
            if c.kind == "Param" {
                String text = c.text
                Int split = -1
                Int si = 0
                while si < text.length() {
                    if text.substring(si, 1) == " " { split = si }
                    si = si + 1
                }
                if split > 0 {
                    self.addScope(text.substring(split + 1, text.length() - split - 1), text.substring(0, split))
                }
            }
            if c.kind == "Block" {
                Int j = 0
                while j < c.kids.length() {
                    AstNode st = c.kids.get(j)
                    if st.kind == "Return" && st.kids.length() > 0 {
                        String result = self.simpleExprType(st.kids.get(0))
                        while self.scopeNames.length() > mark { self.scopeNames.remove(self.scopeNames.length() - 1); self.scopeTypes.remove(self.scopeTypes.length() - 1); }
                        return result
                    }
                    j = j + 1
                }
            }
            i = i + 1
        }
        while self.scopeNames.length() > mark { self.scopeNames.remove(self.scopeNames.length() - 1); self.scopeTypes.remove(self.scopeTypes.length() - 1); }
        return "Any"
    }

    Bool inferTypePattern(String pattern, String actual, List<String> names, List<String> inferred) {
        if pattern.length() > 1 && pattern.substring(pattern.length() - 1, 1) == "?" {
            return self.inferTypePattern(pattern.substring(0, pattern.length() - 1), actual, names, inferred)
        }
        Int ni = 0
        while ni < names.length() {
            if pattern == names.get(ni) {
                if actual == "Any" {
                    return true
                }
                if inferred.get(ni) == "" {
                    inferred.set(ni, actual)
                } else if inferred.get(ni) != actual {
                    return false
                }
                return true
            }
            ni = ni + 1
        }
        if pattern.startsWith("List<") && actual.startsWith("List<") &&
           pattern.substring(pattern.length() - 1, 1) == ">" &&
           actual.substring(actual.length() - 1, 1) == ">" {
            return self.inferTypePattern(
                pattern.substring(5, pattern.length() - 6),
                actual.substring(5, actual.length() - 6), names, inferred)
        }
        if pattern.startsWith("Result<") && actual.startsWith("Result<") &&
           pattern.substring(pattern.length() - 1, 1) == ">" &&
           actual.substring(actual.length() - 1, 1) == ">" {
            List<String> patternParts = splitTop(pattern.substring(7, pattern.length() - 8))
            List<String> actualParts = splitTop(actual.substring(7, actual.length() - 8))
            if patternParts.length() != 2 || actualParts.length() != 2 {
                return false
            }
            if !self.inferTypePattern(patternParts.get(0), actualParts.get(0), names, inferred) {
                return false
            }
            return self.inferTypePattern(patternParts.get(1), actualParts.get(1), names, inferred)
        }
        if pattern.indexOf("(") >= 0 && actual == "Any" {
            return true
        }
        Int pparen = pattern.indexOf("(")
        Int aparen = actual.indexOf("(")
        if pparen > 0 && aparen > 0 {
            String pret = pattern.substring(0, pparen).trim()
            String aret = actual.substring(0, aparen).trim()
            if !self.inferTypePattern(pret, aret, names, inferred) { return false }
            String pin = pattern.substring(pparen + 1, pattern.length() - pparen - 2)
            String ain = actual.substring(aparen + 1, actual.length() - aparen - 2)
            List<String> pps = splitTop(pin)
            List<String> aps = splitTop(ain)
            if pps.length() != aps.length() { return false }
            Int fi = 0
            while fi < pps.length() {
                if !self.inferTypePattern(pps.get(fi).trim(), aps.get(fi).trim(), names, inferred) { return false }
                fi = fi + 1
            }
            return true
        }
        Int gp = pattern.indexOf("<")
        if gp > 0 && actual.startsWith(pattern.substring(0, gp) + "__") {
            String suffix = actual.substring(gp + 2, actual.length() - gp - 2)
            List<String> aa = suffix.split("_")
            List<String> pp = splitTop(pattern.substring(gp + 1, pattern.length() - gp - 2))
            if pp.length() != aa.length() { return false }
            Int gi = 0
            while gi < pp.length() {
                if !self.inferTypePattern(pp.get(gi).trim(), aa.get(gi).trim(), names, inferred) { return false }
                gi = gi + 1
            }
            return true
        }
        Int ga = actual.indexOf("<")
        if gp > 0 && ga > 0 && pattern.substring(pattern.length() - 1, 1) == ">" &&
           actual.substring(actual.length() - 1, 1) == ">" &&
           pattern.substring(0, gp) == actual.substring(0, ga) {
            List<String> pp = splitTop(pattern.substring(gp + 1, pattern.length() - gp - 2))
            List<String> aa = splitTop(actual.substring(ga + 1, actual.length() - ga - 2))
            if pp.length() != aa.length() { return false }
            Int gi = 0
            while gi < pp.length() {
                if !self.inferTypePattern(pp.get(gi).trim(), aa.get(gi).trim(), names, inferred) { return false }
                gi = gi + 1
            }
            return true
        }
        return pattern == actual
    }

    String angleFromMangled(String ty) {
        Int u = ty.indexOf("__")
        if u < 0 {
            return ty
        }
        String base = ty.substring(0, u)
        String rest = ty.substring(u + 2, ty.length() - u - 2)
        if rest.length() > 0 && rest.substring(rest.length() - 1, 1) == "_" {
            rest = rest.substring(0, rest.length() - 1)
        }
        if rest == "" {
            return ty
        }
        List<String> parts = rest.split("_")
        String joined = ""
        Int i = 0
        while i < parts.length() {
            if parts.get(i) != "" {
                if joined != "" { joined = joined + "," }
                joined = joined + parts.get(i)
            }
            i = i + 1
        }
        return base + "<" + joined + ">"
    }

    String typeArgsFor(AstNode call) {
        if call.kind == "GenericCall" && call.kids.length() > 0 {
            return call.kids.get(0).text
        }
        AstNode fn = self.findGeneric(call.text)
        if fn.kind != "Func" {
            return ""
        }
        List<String> names = self.typeParams(fn)
        if names.length() == 0 {
            return ""
        }
        List<String> actual = []
        Int ai = 0
        while ai < call.kids.length() {
            actual.push(self.angleFromMangled(self.argType(call.kids.get(ai))))
            ai = ai + 1
        }
        List<String> inferred = []
        Int ni = 0
        while ni < names.length() {
            inferred.push("")
            ni = ni + 1
        }
        Int pi = 0
        Int argi = 0
        while pi < fn.kids.length() {
            AstNode p = fn.kids.get(pi)
            if p.kind == "Param" {
                String ptext = p.text
                Int splitAt = -1
                Int si = 0
                while si < ptext.length() {
                    if ptext.substring(si, 1) == " " {
                        splitAt = si
                    }
                    si = si + 1
                }
                if splitAt > 0 && argi < actual.length() {
                    AstNode argNode = call.kids.get(argi)
                    String patternType = ptext.substring(0, splitAt)
                    if argNode.kind == "Lambda" && patternType.indexOf("(") >= 0 {
                        String returnPattern = patternType.substring(0, patternType.indexOf("("))
                        String returnType = self.inferLambdaReturn(argNode)
                        if returnType != "Any" && !self.inferTypePattern(returnPattern, returnType, names, inferred) {
                            return ""
                        }
                        String inside = patternType.substring(patternType.indexOf("(") + 1, patternType.length() - patternType.indexOf("(") - 2)
                        List<String> patternArgs = splitTop(inside)
                        Int lpi = 0
                        Int api = 0
                        while lpi < argNode.kids.length() {
                            AstNode lp = argNode.kids.get(lpi)
                            if lp.kind == "Param" && api < patternArgs.length() {
                                String lpText = lp.text
                                Int lpSplit = -1
                                Int lsi = 0
                                while lsi < lpText.length() {
                                    if lpText.substring(lsi, 1) == " " { lpSplit = lsi }
                                    lsi = lsi + 1
                                }
                                if lpSplit > 0 && !self.inferTypePattern(patternArgs.get(api).trim(), lpText.substring(0, lpSplit), names, inferred) {
                                    return ""
                                }
                                api = api + 1
                            }
                            lpi = lpi + 1
                        }
                    } else {
                        if !self.inferTypePattern(patternType, actual.get(argi), names, inferred) {
                            return ""
                        }
                    }
                }
                argi = argi + 1
            }
            pi = pi + 1
        }
        String res = ""
        Int i = 0
        while i < inferred.length() {
            if inferred.get(i) == "" {
                return ""
            }
            if res != "" {
                res = res + ","
            }
            res = res + inferred.get(i)
            i = i + 1
        }
        return res
    }

    AstNode walk(AstNode n) {
        if n.kind == "MethodCall" || n.kind == "Call" { n = self.rewriteGenericMethodCall(n) }
        Bool isFn = n.kind == "Func"
        if isFn {
            self.collectScope(n)
        }
        if n.kind == "Ret" || n.kind == "Param" || n.kind == "Field" || n.kind == "Local" ||
           n.kind == "New" || n.kind == "TypeArgs" || n.kind == "Base" || n.kind == "Implements" {
            n.text = self.rewriteType(n.text)
        }
        if n.kind == "GenericCall" || (n.kind == "Call" && self.findGeneric(n.text).kind == "Func") {
            AstNode fn = self.findGeneric(n.text)
            if fn.kind == "Func" {
                String tas = self.typeArgsFor(n)
                if tas != "" {
                    List<String> args = splitTop(tas)
                    String sname = self.specialize(fn, args)
                    if sname != "" {
                        n.kind = "Call"
                        n.text = sname
                        if n.kids.length() > 0 && n.kids.get(0).kind == "TypeArgs" {
                            n.kids.remove(0)
                        }
                    }
                }
            }
        }
        Int i = 0
        while i < n.kids.length() {
            n.setKid(i, self.walk(n.kids.get(i)))
            i = i + 1
        }
        return n
    }

    AstNode cloneAst(AstNode n) {
        AstNode c = new AstNode(n.kind, n.text, n.line, n.col)
        c.isFinalField = n.isFinalField
        c.packageName = n.packageName
        c.resolvedAnnotationName = n.resolvedAnnotationName
        c.annotationError = n.annotationError
        c.typeAnnotations = n.typeAnnotations
        Int ai = 0
        while ai < n.annotations.length() {
            c.annotate(n.annotations.get(ai))
            ai = ai + 1
        }
        Int i = 0
        while i < n.kids.length() {
            c.add(self.cloneAst(n.kids.get(i)))
            i = i + 1
        }
        return c
    }

    Bool hasMember(AstNode cls, AstNode member) {
        Int i = 0
        while i < cls.kids.length() {
            AstNode k = cls.kids.get(i)
            if k.kind == member.kind && k.text == member.text {
                return true
            }
            if k.kind == "Field" && member.kind == "Field" {
                List<String> a = k.text.split(" ")
                List<String> b = member.text.split(" ")
                if a.length() >= 2 && b.length() >= 2 && a.get(1) == b.get(1) {
                    return true
                }
            }
            i = i + 1
        }
        return false
    }

    Void flattenClass(AstNode cls) {
        String baseName = ""
        Int i = 0
        while i < cls.kids.length() {
            AstNode k = cls.kids.get(i)
            if k.kind == "Base" {
                baseName = k.text
            }
            i = i + 1
        }
        if baseName == "" {
            return
        }
        AstNode base = self.findClass(baseName)
        if base.kind == "None" {
            return
        }
        self.flattenClass(base)
        i = 0
        while i < base.kids.length() {
            AstNode k = base.kids.get(i)
            if (k.kind == "Field" || k.kind == "Method") && !self.hasMember(cls, k) {
                cls.add(self.cloneAst(k))
            }
            i = i + 1
        }
    }

    String gmName(String className, String methodName) {
        return "__gm_" + className + "_" + methodName
    }

    AstNode replaceSelf(AstNode n) {
        AstNode c = new AstNode(n.kind, n.text, n.line, n.col)
        c.isFinalField = n.isFinalField
        c.packageName = n.packageName
        c.resolvedAnnotationName = n.resolvedAnnotationName
        c.annotationError = n.annotationError
        c.typeAnnotations = n.typeAnnotations
        if n.kind == "Name" && n.text == "self" { c.text = "__self" }
        if n.kind == "Call" && n.text.startsWith("self.") { c.text = "__self." + n.text.substring(5, n.text.length() - 5) }
        Int i = 0
        while i < n.kids.length() { c.add(self.replaceSelf(n.kids.get(i))); i = i + 1 }
        return c
    }

    Void desugarGenericMethods() {
        Int ci = 0
        while ci < self.program.kids.length() {
            AstNode cls = self.program.kids.get(ci)
            if cls.kind == "Class" || cls.kind == "Struct" {
                List<String> classParams = self.typeParams(cls)
                List<Int> removeAt = []
                Int mi = 0
                while mi < cls.kids.length() {
                    AstNode m = cls.kids.get(mi)
                    if m.kind == "Method" && self.hasTypeParams(m) {
                        List<String> methodParams = self.typeParams(m)
                        Bool isStatic = self.methodIsStatic(m)
                        List<String> combined = []
                        Int pi = 0
                        if !isStatic {
                            while pi < classParams.length() { combined.push(classParams.get(pi)); pi = pi + 1 }
                        }
                        pi = 0
                        while pi < methodParams.length() {
                            Bool found = false
                            Int qi = 0
                            while qi < combined.length() {
                                if combined.get(qi) == methodParams.get(pi) { found = true; break }
                                qi = qi + 1
                            }
                            if !found { combined.push(methodParams.get(pi)) }
                            pi = pi + 1
                        }
                        AstNode fn = new AstNode("Func", self.gmName(cls.text, m.text), m.line, m.col)
                        fn.packageName = cls.packageName
                        AstNode tp = new AstNode("TypeParams", "", m.line, m.col)
                        pi = 0
                        while pi < combined.length() { tp.add(new AstNode("TypeParam", combined.get(pi), m.line, m.col)); pi = pi + 1 }
                        fn.add(tp)
                        pi = 0
                        while pi < m.kids.length() {
                            AstNode k = m.kids.get(pi)
                            if k.kind == "Ret" { fn.add(self.replaceSelf(k)) }
                            pi = pi + 1
                        }
                        if !isStatic {
                            String recvType = cls.text
                            if classParams.length() > 0 { recvType = cls.text + "<" + self.joinTypeArgs(classParams) + ">" }
                            fn.add(new AstNode("Param", recvType + " __self", m.line, m.col))
                        }
                        pi = 0
                        while pi < m.kids.length() {
                            AstNode k = m.kids.get(pi)
                            if k.kind == "Param" || k.kind == "Block" { fn.add(self.replaceSelf(k)) }
                            pi = pi + 1
                        }
                        self.program.add(fn)
                        self.gmClasses.push(cls.text)
                        self.gmMethods.push(m.text)
                        if isStatic { self.gmStatic.push(1) } else { self.gmStatic.push(0) }
                        removeAt.push(mi)
                    }
                    mi = mi + 1
                }
                Int ri = removeAt.length() - 1
                while ri >= 0 { cls.kids.remove(removeAt.get(ri)); ri = ri - 1 }
            }
            ci = ci + 1
        }
    }

    AstNode rewriteGenericMethodCall(AstNode n) {
        String className = ""
        String classArgsText = ""
        AstNode recv = new AstNode("None", "", n.line, n.col)
        Bool methodCall = n.kind == "MethodCall"
        Bool receiverInKids = n.kind == "MethodCall"
        if methodCall && n.kids.length() > 0 {
            recv = n.kids.get(0)
            if recv.kind == "Call" || recv.kind == "MethodCall" {
                recv = self.rewriteGenericMethodCall(recv)
                n.setKid(0, recv)
            }
            String rt = self.simpleExprType(recv)
            if rt != "Any" {
                if rt.startsWith("Box<") || rt.indexOf("<") > 0 {
                    classArgsText = self.joinTypeArgs(self.genericArgsOf(rt))
                } else if rt.indexOf("__") > 0 {
                    classArgsText = rt.substring(rt.indexOf("__") + 2, rt.length() - rt.indexOf("__") - 2).replace("_", ",")
                }
                className = self.genericBase(rt)
                Int uu = className.indexOf("__")
                if uu > 0 {
                    String baseCandidate = className.substring(0, uu)
                    if self.isGenericMethod(baseCandidate, n.text) { className = baseCandidate }
                }
            }
            else if recv.kind == "Name" && self.findClass(recv.text).kind != "None" { className = recv.text }
        } else if n.kind == "Call" {
            Int dot = lastDot(n.text)
            if dot > 0 {
                String recvName = n.text.substring(0, dot)
                AstNode recvNode = new AstNode("Name", recvName, n.line, n.col)
                String rt = self.simpleExprType(recvNode)
                if rt != "Any" {
                    className = self.genericBase(rt)
                    Int uu = className.indexOf("__")
                    if uu > 0 {
                        String baseCandidate = className.substring(0, uu)
                        if self.isGenericMethod(baseCandidate, n.text.substring(dot + 1, n.text.length() - dot - 1)) { className = baseCandidate }
                    }
                    methodCall = true
                    recv = recvNode
                } else {
                    className = recvName
                }
            }
        }
        if className == "" { return n }
        String originalName = n.text
        if n.kind == "Call" {
            Int dot2 = lastDot(n.text)
            if dot2 > 0 { originalName = n.text.substring(dot2 + 1, n.text.length() - dot2 - 1) }
        }
        if !self.isGenericMethod(className, originalName) { return n }
        Bool isStatic = self.isGenericMethodStatic(className, originalName)
        String gname = self.gmName(className, originalName)
        AstNode call = new AstNode("Call", gname, n.line, n.col)
        Int start = 0
        if methodCall {
            if !isStatic { call.add(recv) }
            if receiverInKids { start = 1 }
        }
        if start < n.kids.length() && n.kids.get(start).kind == "TypeArgs" {
            String explicitArgs = n.kids.get(start).text
            String combinedArgs = explicitArgs
            if classArgsText != "" { combinedArgs = classArgsText + "," + explicitArgs }
            AstNode gf = self.findGeneric(gname)
            if gf.kind == "Func" {
                String sname = self.specialize(gf, splitTop(combinedArgs))
                if sname != "" { call.text = sname }
            }
            start = start + 1
        }
        while start < n.kids.length() { call.add(n.kids.get(start)); start = start + 1 }
        if call.text == gname {
            String inferredArgs = self.typeArgsFor(call)
            if inferredArgs != "" {
                AstNode gf2 = self.findGeneric(gname)
                if gf2.kind == "Func" {
                    String sname = self.specialize(gf2, splitTop(inferredArgs))
                    if sname != "" { call.text = sname }
                }
            }
        }
        return call
    }

    String firstTypeToken(String text) {
        Int i = 0
        while i < text.length() {
            if text.substring(i, 1) == " " { return text.substring(0, i) }
            i = i + 1
        }
        return text
    }

    AstNode inferGenericStaticCall(AstNode n, String expected) {
        if n.kind != "Call" || expected == "" {
            return n
        }
        AstNode fn = self.findGeneric(n.text)
        if fn.kind != "Func" {
            return n
        }
        List<String> names = self.typeParams(fn)
        if names.length() == 0 {
            return n
        }
        List<String> inferred = []
        Int i = 0
        while i < names.length() {
            inferred.push("")
            i = i + 1
        }
        if !self.inferTypePattern(self.retTypeText(fn), expected, names, inferred) {
            return n
        }
        Int k = 0
        while k < inferred.length() {
            if inferred.get(k) == "" { return n }
            k = k + 1
        }
        String sname = self.specialize(fn, inferred)
        if sname != "" { n.text = sname }
        return n
    }

    Bool inferGenericStaticCalls(AstNode n, String expected, String curRet) {
        if self.hasTypeParams(n) {
            return false
        }
        Bool changed = false
        if n.kind == "Call" {
            String before = n.text
            n = self.inferGenericStaticCall(n, expected)
            if n.text != before { changed = true }
        }
        String childExpected = ""
        String childRet = curRet
        if n.kind == "Local" || n.kind == "Field" {
            childExpected = self.firstTypeToken(n.text)
        } else if n.kind == "Return" {
            childExpected = curRet
        } else if n.kind == "Func" || n.kind == "Method" || n.kind == "Ctor" || n.kind == "Deinit" {
            childRet = self.retTypeText(n)
        }
        Bool childChanged = false
        Int i = 0
        while i < n.kids.length() {
            if self.inferGenericStaticCalls(n.kids.get(i), childExpected, childRet) {
                childChanged = true
            }
            i = i + 1
        }
        if (n.kind == "Local" || n.kind == "Field") && childChanged {
            n.text = self.rewriteType(n.text)
        }
        if n.kind == "New" {
            n.text = self.rewriteType(n.text)
        }
        if n.kind == "Func" || n.kind == "Method" || n.kind == "Ctor" || n.kind == "Deinit" {
            Int ri = 0
            while ri < n.kids.length() {
                if n.kids.get(ri).kind == "Ret" {
                    n.kids.get(ri).text = self.rewriteType(n.kids.get(ri).text)
                }
                ri = ri + 1
            }
        }
        if childChanged { changed = true }
        return changed
    }

    AstNode run() {
        self.desugarGenericMethods()
        self.collectUsedMethods()
        Int i = 0
        while i < self.program.kids.length() {
            AstNode n = self.program.kids.get(i)
            if (n.kind == "Class" || n.kind == "Struct") && !self.hasTypeParams(n) {
                self.flattenClass(n)
            }
            i = i + 1
        }
        i = 0
        while i < self.program.kids.length() {
            AstNode n = self.program.kids.get(i)
            if n.kind == "Func" && !self.hasTypeParams(n) {
                self.program.setKid(i, self.walk(n))
            }
            if (n.kind == "Class" || n.kind == "Struct") && !self.hasTypeParams(n) {
                self.program.setKid(i, self.walk(n))
            }
            i = i + 1
        }
        self.inferGenericStaticCalls(self.program, "", "")
        return self.program
    }
}

class AnnotationDiag {
    final String code
    final String msg
    final Int line
    final Int col

    AnnotationDiag(String code, String msg, Int line, Int col) {
        self.code = code
        self.msg = msg
        self.line = line
        self.col = col
    }
}

class AnnotationType {
    final String name
    final List<String> targets
    String retention
    Bool repeatable
    final List<String> fieldNames
    final List<String> fieldTypes
    final List<String> fieldRequired
    final List<AstNode> fieldDefaults

    AnnotationType(String name, List<String> targets, String retention, Bool repeatable) {
        self.name = name
        self.targets = targets
        self.retention = retention
        self.repeatable = repeatable
        self.fieldNames = []
        self.fieldTypes = []
        self.fieldRequired = []
        self.fieldDefaults = []
    }

    Void addField(String name, String ty, Bool required, AstNode def) {
        self.fieldNames.push(name)
        self.fieldTypes.push(ty)
        if required {
            self.fieldRequired.push("1")
        } else {
            self.fieldRequired.push("0")
        }
        self.fieldDefaults.push(def)
    }

    Void clearTargets() {
        while self.targets.length() > 0 {
            self.targets.remove(self.targets.length() - 1)
        }
    }

    Bool allows(String target) {
        if self.targets.length() == 0 {
            return target != "TypeUse"
        }
        Int i = 0
        while i < self.targets.length() {
            if self.targets.get(i) == target {
                return true
            }
            i = i + 1
        }
        return false
    }
}

class BuiltinDescriptor {
    final String name
    final List<String> targets
    final String retention
    final Bool repeatable
    final String handler

    BuiltinDescriptor(String name, List<String> targets, String retention, Bool repeatable, String handler) {
        self.name = name
        self.targets = targets
        self.retention = retention
        self.repeatable = repeatable
        self.handler = handler
    }
}

List<BuiltinDescriptor> builtinDescriptors() {
    List<BuiltinDescriptor> out = []
    List<String> meta = []
    meta.push("Annotation")
    out.push(new BuiltinDescriptor("Target", meta, "Binary", false, "meta.target"))
    out.push(new BuiltinDescriptor("Retention", meta, "Binary", false, "meta.retention"))
    out.push(new BuiltinDescriptor("Repeatable", meta, "Binary", false, "meta.repeatable"))
    List<String> decl = irDeclTargets()
    out.push(new BuiltinDescriptor("Deprecated", decl, "Binary", false, "builtin.deprecated"))
    out.push(new BuiltinDescriptor("SuppressWarnings", decl, "Binary", false, "builtin.suppress"))
    List<String> fieldTarget = []
    fieldTarget.push("Field")
    out.push(new BuiltinDescriptor("ReadOnly", fieldTarget, "Binary", false, "builtin.readonly"))
    out.push(new BuiltinDescriptor("WriteOnly", fieldTarget, "Binary", false, "builtin.writeonly"))
    List<String> methodTarget = []
    methodTarget.push("Method")
    out.push(new BuiltinDescriptor("Override", methodTarget, "Binary", false, "builtin.override"))
    List<String> mustTarget = []
    mustTarget.push("Type")
    mustTarget.push("Method")
    out.push(new BuiltinDescriptor("MustUse", mustTarget, "Binary", false, "builtin.mustuse"))
    return out
}

class AnnotationChecker {
    final String file
    final AstNode program
    final List<AnnotationType> types
    final List<String> enumNames
    final List<String> enumItemNames
    final List<String> enumItemOwners
    final List<String> roOwners
    final List<String> roFields
    final List<String> depFuncs
    final List<String> depTypes
    final List<String> depAnnos
    final List<String> depMethods
    final List<String> depFields
    final List<String> depItems
    final List<String> depCtors
    final List<String> classNames
    final List<AnnotationDiag> warnings
    final List<String> validated
    String error
    String errorCode
    Int errorLine
    Int errorCol

    AnnotationChecker(String file, AstNode program) {
        self.file = file
        self.program = program
        self.types = []
        self.enumNames = []
        self.enumItemNames = []
        self.enumItemOwners = []
        self.roOwners = []
        self.roFields = []
        self.depFuncs = []
        self.depTypes = []
        self.depAnnos = []
        self.depMethods = []
        self.depFields = []
        self.depItems = []
        self.depCtors = []
        self.classNames = []
        self.warnings = []
        self.validated = []
        self.error = ""
        self.errorCode = ""
        self.errorLine = 1
        self.errorCol = 1
    }

    Bool hasError() {
        return self.error != ""
    }

    Void fail(String code, String msg, AstNode n) {
        if self.error == "" {
            self.error = msg
            self.errorCode = code
            self.errorLine = n.line
            self.errorCol = n.col
        }
    }

    Void warn(String code, String msg, AstNode n, AstNode owner) {
        if code != "AN0015" && self.suppressed(owner, code) {
            return
        }
        Int i = 0
        while i < self.warnings.length() {
            AnnotationDiag old = self.warnings.get(i)
            if old.code == code && old.line == n.line && old.col == n.col && old.msg == msg {
                return
            }
            i = i + 1
        }
        self.warnings.push(new AnnotationDiag(code, msg, n.line, n.col))
    }

    Void failAt(String code, String msg, AstNode n, AstNode owner) {
        if code != "AN0015" && self.suppressed(owner, code) {
            return
        }
        self.fail(code, msg, n)
    }

    Bool suppressed(AstNode owner, String code) {
        if owner.kind == "None" {
            return false
        }
        Int i = 0
        while i < owner.annotations.length() {
            AstNode use = owner.annotations.get(i)
            if use.text == "SuppressWarnings" {
                Int j = 0
                while j < use.kids.length() {
                    AstNode arg = use.kids.get(j)
                    if arg.kids.length() > 0 {
                        AstNode v = arg.kids.get(0)
                        if v.kind == "String" && self.unquote(v.text) == code {
                            return true
                        }
                    }
                    j = j + 1
                }
            }
            i = i + 1
        }
        return false
    }

    List<String> allTargets() {
        List<String> r = []
        r.push("Package")
        r.push("Type")
        r.push("Annotation")
        r.push("TypeParameter")
        r.push("Field")
        r.push("Method")
        r.push("Constructor")
        r.push("Deinit")
        r.push("Parameter")
        r.push("TypeUse")
        r.push("EnumItem")
        return r
    }

    List<String> declTargets() {
        List<String> r = []
        Int i = 0
        while i < self.allTargets().length() {
            String t = self.allTargets().get(i)
            if t != "TypeUse" {
                r.push(t)
            }
            i = i + 1
        }
        return r
    }

    List<String> retentionNames() {
        List<String> r = []
        r.push("Source")
        r.push("Binary")
        r.push("Runtime")
        return r
    }

    List<String> knownCodes() {
        List<String> r = []
        r.push("AN0001")
        r.push("AN0002")
        r.push("AN0003")
        r.push("AN0004")
        r.push("AN0005")
        r.push("AN0006")
        r.push("AN0007")
        r.push("AN0008")
        r.push("AN0009")
        r.push("AN0010")
        r.push("AN0011")
        r.push("AN0012")
        r.push("AN0013")
        r.push("AN0014")
        r.push("AN0015")
        r.push("AN0016")
        r.push("AN0017")
        r.push("AN0018")
        r.push("AN0019")
        r.push("AN0020")
        r.push("AN0021")
        r.push("AN0022")
        r.push("AN0023")
        r.push("AN0024")
        r.push("AN0025")
        r.push("AN0026")
        r.push("AN0027")
        r.push("AN0028")
        return r
    }

    Bool listHas(List<String> items, String v) {
        Int i = 0
        while i < items.length() {
            if items.get(i) == v {
                return true
            }
            i = i + 1
        }
        return false
    }

    Bool isReserved(String name) {
        return name == "Immediate" || name == "NoAlloc" || name == "Pure" ||
            name == "Sendable" || name == "tasks" || name == "arena" || name == "Inherited"
    }

    Bool isBuiltin(String name) {
        return name == "Target" || name == "Retention" || name == "Repeatable" ||
            name == "Deprecated" || name == "SuppressWarnings" ||
            name == "ReadOnly" || name == "WriteOnly" || name == "Override" || name == "MustUse"
    }

    Int findType(String name) {
        Int i = 0
        while i < self.types.length() {
            if self.types.get(i).name == name { return i }
            i = i + 1
        }
        if name.indexOf(".") >= 0 { return -1 }
        Int found = -1
        i = 0
        while i < self.types.length() {
            String candidate = self.types.get(i).name
            Int dot = candidate.length() - 1
            while dot >= 0 {
                if candidate.substring(dot, 1) == "." { break }
                dot = dot - 1
            }
            String simple = candidate
            if dot >= 0 { simple = candidate.substring(dot + 1, candidate.length() - dot - 1) }
            if simple == name {
                if found >= 0 { return -1 }
                found = i
            }
            i = i + 1
        }
        return found
    }

    Int findTypeFor(String name, String ownerPkg) {
        if name.indexOf(".") >= 0 { return self.findType(name) }
        Int found = -1
        Int hits = 0
        String own = ownerPkg + "." + name
        Int direct = self.findType(own)
        if direct >= 0 { return direct }
        Int i = 0
        while i < unitImportOwners.length() {
            if unitImportOwners.get(i) == ownerPkg {
                Int candidate = self.findType(unitImportPkgs.get(i) + "." + name)
                if candidate >= 0 { found = candidate; hits = hits + 1 }
            }
            i = i + 1
        }
        if hits == 1 { return found }
        if hits > 1 { return -2 }
        return self.findType(name)
    }

    Void addBuiltin(String name, List<String> targets, Bool repeatable) {
        self.types.push(new AnnotationType(name, targets, "Binary", repeatable))
    }

    Void initBuiltins() {
        List<BuiltinDescriptor> descriptors = builtinDescriptors()
        Int i = 0
        while i < descriptors.length() {
            BuiltinDescriptor d = descriptors.get(i)
            self.addBuiltin(d.name, d.targets, d.repeatable)
            i = i + 1
        }
    }

    String unquote(String s) {
        if s.length() >= 2 && s.substring(0, 1) == "\"" && s.substring(s.length() - 1, 1) == "\"" {
            return s.substring(1, s.length() - 2)
        }
        return s
    }

    String pathOf(AstNode n) {
        if n.kind == "Name" {
            return n.text
        }
        if n.kind == "Member" && n.kids.length() > 0 {
            String b = self.pathOf(n.kids.get(0))
            if b == "" {
                return n.text
            }
            return b + "." + n.text
        }
        if n.kind == "String" {
            return self.unquote(n.text)
        }
        return ""
    }

    Bool isEnumItem(String path) {
        Int i = 0
        while i < self.enumItemNames.length() {
            String full = self.enumItemOwners.get(i) + "." + self.enumItemNames.get(i)
            if full == path {
                return true
            }
            i = i + 1
        }
        return false
    }

    String enumOwnerOf(String path) {
        Int i = 0
        while i < self.enumItemNames.length() {
            String full = self.enumItemOwners.get(i) + "." + self.enumItemNames.get(i)
            if full == path {
                return self.enumItemOwners.get(i)
            }
            i = i + 1
        }
        return ""
    }

    String constType(AstNode n) {
        if n.kind == "Int" {
            return "Int"
        }
        if n.kind == "Long" {
            return "Long"
        }
        if n.kind == "Double" {
            return "Double"
        }
        if n.kind == "Bool" {
            return "Bool"
        }
        if n.kind == "Char" {
            return "Char"
        }
        if n.kind == "String" {
            return "String"
        }
        if n.kind == "Unary" && n.kids.length() > 0 {
            return self.constType(n.kids.get(0))
        }
        if n.kind == "ArrayLit" {
            if n.kids.length() == 0 {
                return "Any[]"
            }
            return self.constType(n.kids.get(0)) + "[]"
        }
        if n.kind == "AnnotationUse" {
            return n.text
        }
        String p = self.pathOf(n)
        if p != "" && self.isEnumItem(p) {
            return self.enumOwnerOf(p)
        }
        if n.kind == "Name" || n.kind == "Member" {
            return "Type"
        }
        return "Unknown"
    }

    Bool isConstValue(AstNode n) {
        if n.kind == "Int" || n.kind == "Double" || n.kind == "Bool" ||
           n.kind == "Char" || n.kind == "String" {
            return true
        }
        if n.kind == "Unary" && n.kids.length() > 0 {
            String t = self.constType(n.kids.get(0))
            return t == "Int" || t == "Double"
        }
        if n.kind == "ArrayLit" {
            Int i = 0
            while i < n.kids.length() {
                if !self.isConstValue(n.kids.get(i)) {
                    return false
                }
                i = i + 1
            }
            return true
        }
        if n.kind == "AnnotationUse" {
            return true
        }
        String p = self.pathOf(n)
        if p != "" && (self.isEnumItem(p) || self.findType(p) >= 0) {
            return true
        }
        return false
    }

    Bool numericType(String ty) {
        return ty == "Int" || ty == "Int32" || ty == "Int64" || ty == "Long" ||
            ty == "UInt16" || ty == "Int128" || ty == "Float" || ty == "Double"
    }

    Bool accepts(String fieldType, AstNode arg) {
        String ft = fieldType
        if ft.length() > 1 && ft.substring(ft.length() - 1, 1) == "?" {
            ft = ft.substring(0, ft.length() - 1)
        }
        String ct = self.constType(arg)
        if ft == ct {
            return true
        }
        if self.numericType(ft) && (ct == "Int" || ct == "Double") {
            if ft == "Double" || ft == "Float" || ct == "Int" {
                return true
            }
        }
        if ft == "Type" || ft == "TypeRef" {
            return arg.kind == "Name" || arg.kind == "Member" || arg.kind == "String"
        }
        if ft.length() > 2 && ft.substring(ft.length() - 2, 2) == "[]" {
            if arg.kind != "ArrayLit" {
                return false
            }
            String et = ft.substring(0, ft.length() - 2)
            Int i = 0
            while i < arg.kids.length() {
                if !self.accepts(et, arg.kids.get(i)) {
                    return false
                }
                i = i + 1
            }
            return true
        }
        if arg.kind == "AnnotationUse" && arg.text == ft {
            return true
        }
        String p = self.pathOf(arg)
        if p != "" && self.enumOwnerOf(p) == ft {
            return true
        }
        return false
    }

    Bool constantTypeAllowed(String ty) {
        String base = ty
        if base.length() > 1 && base.substring(base.length() - 1, 1) == "?" {
            base = base.substring(0, base.length() - 1)
        }
        if base.length() > 2 && base.substring(base.length() - 2, 2) == "[]" {
            return self.constantTypeAllowed(base.substring(0, base.length() - 2))
        }
        if base == "Bool" || base == "Int" || base == "Int32" || base == "Int64" ||
           base == "Long" || base == "UInt16" || base == "Int128" ||
           base == "Float" || base == "Double" || base == "Char" || base == "String" ||
           base == "Type" || base == "TypeRef" {
            return true
        }
        if self.listHas(self.enumNames, base) {
            return true
        }
        if self.findType(base) >= 0 {
            return true
        }
        return false
    }

    Void collectTypes() {
        Int i = 0
        while i < self.program.kids.length() {
            AstNode n = self.program.kids.get(i)
            if n.kind == "Enum" {
                self.enumNames.push(n.text)
                Int j = 0
                while j < n.kids.length() {
                    AstNode k = n.kids.get(j)
                    if k.kind == "EnumItem" {
                        self.enumItemNames.push(k.text)
                        self.enumItemOwners.push(n.text)
                    }
                    j = j + 1
                }
            }
            if n.kind == "Class" || n.kind == "Struct" {
                self.classNames.push(n.text)
            }
            i = i + 1
        }
        i = 0
        while i < self.program.kids.length() {
            AstNode n = self.program.kids.get(i)
            if n.kind == "AnnotationDecl" {
                String pkg = declPackageOf(n)
                String qualified = n.text
                if pkg != "" { qualified = pkg + "." + n.text }
                if self.findType(qualified) >= 0 {
                    self.fail("AN0001", "duplicate annotation type: " + qualified, n)
                } else {
                    self.types.push(new AnnotationType(qualified, self.declTargets(), "Binary", false))
                }
            }
            i = i + 1
        }
    }

    Void validateAnnotationDecl(AstNode d) {
        Int ti = self.findTypeFor(d.text, declPackageOf(d))
        if ti < 0 {
            return
        }
        String validateKey = d.text
        if declPackageOf(d) != "" { validateKey = declPackageOf(d) + "." + d.text }
        if self.listHas(self.validated, validateKey) {
            self.validateUses(d, "Annotation", d)
            return
        }
        self.validated.push(validateKey)
        AnnotationType t = self.types.get(ti)
        Bool hasTarget = false
        Int i = 0
        while i < d.annotations.length() {
            AstNode use = d.annotations.get(i)
            if use.text == "Target" {
                hasTarget = true
                t.clearTargets()
                if use.kids.length() == 0 {
                    self.failAt("AN0009", "@Target needs at least one target", use, d)
                }
                Int j = 0
                while j < use.kids.length() {
                    AstNode arg = use.kids.get(j)
                    String path = ""
                    if arg.kids.length() > 0 {
                        path = self.pathOf(arg.kids.get(0))
                    }
                    if !self.listHas(self.allTargets(), path) {
                        self.failAt("AN0009", "invalid @Target member: " + path, use, d)
                    } else if !self.listHas(t.targets, path) {
                        t.targets.push(path)
                    }
                    j = j + 1
                }
            } else if use.text == "Retention" {
                String rp = ""
                if use.kids.length() == 1 && use.kids.get(0).kids.length() > 0 {
                    rp = self.pathOf(use.kids.get(0).kids.get(0))
                }
                if use.kids.length() != 1 || !self.listHas(self.retentionNames(), rp) {
                    self.failAt("AN0010", "invalid @Retention member", use, d)
                } else {
                    t.retention = rp
                }
            } else if use.text == "Repeatable" {
                if use.kids.length() != 0 {
                    self.failAt("AN0011", "@Repeatable takes no arguments", use, d)
                } else {
                    t.repeatable = true
                }
            }
            i = i + 1
        }
        if hasTarget && t.targets.length() == 0 {
            // all members were invalid; keep the default to avoid cascades.
            Int k = 0
            while k < self.declTargets().length() {
                t.targets.push(self.declTargets().get(k))
                k = k + 1
            }
        }
        i = 0
        while i < d.kids.length() {
            AstNode f = d.kids.get(i)
            if f.kind != "AnnotationField" {
                self.failAt("AN0008", "annotation may only declare fields", f, d)
                i = i + 1
                continue
            }
            List<String> parts = f.text.split(" ")
            if parts.length() < 2 {
                self.failAt("AN0008", "malformed annotation field", f, d)
                i = i + 1
                continue
            }
            String ft = parts.get(0)
            String fn = parts.get(1)
            if !self.constantTypeAllowed(ft) {
                self.failAt("AN0008", "annotation field type is not constant: " + ft, f, d)
            }
            if self.listHas(t.fieldNames, fn) {
                self.failAt("AN0008", "duplicate annotation field: " + fn, f, d)
            }
            Bool hasDefault = f.kids.length() > 0
            if hasDefault {
                AstNode def = f.kids.get(0)
                if !self.isConstValue(def) {
                    self.failAt("AN0008", "annotation default is not constant: " + fn, f, d)
                } else if !self.accepts(ft, def) {
                    self.failAt("AN0008", "annotation default type mismatch: " + fn, f, d)
                }
            }
            AstNode dummy = new AstNode("None", "", f.line, f.col)
            t.addField(fn, ft, !hasDefault, dummy)
            i = i + 1
        }
        self.validateUses(d, "Annotation", d)
    }

    Void validateUses(AstNode owner, String target, AstNode scope) {
        Int i = 0
        while i < owner.annotations.length() && !self.hasError() {
            AstNode use = owner.annotations.get(i)
            self.validateUse(use, target, owner, owner.annotations, scope, i)
            i = i + 1
        }
    }

    Void validateTypeUses(AstNode owner, AstNode scope) {
        Int i = 0
        while i < owner.typeAnnotations.length() && !self.hasError() {
            AstNode use = owner.typeAnnotations.get(i)
            self.validateUse(use, "TypeUse", owner, owner.typeAnnotations, scope, i)
            i = i + 1
        }
    }

    Void validateUse(AstNode use, String target, AstNode owner, List<AstNode> uses, AstNode scope, Int index) {
        if use.annotationError != "" {
            self.failAt("AN0001", use.annotationError, use, scope)
            return
        }
        String name = use.text
        if use.resolvedAnnotationName != "" { name = use.resolvedAnnotationName }
        if self.isReserved(name) {
            self.failAt("AN0001", "reserved annotation cannot be used: @" + name, use, scope)
            return
        }
        Int ti = self.findTypeFor(name, declPackageOf(owner))
        if ti == -2 {
            self.failAt("AN0001", "ambiguous annotation: @" + name, use, scope)
            return
        }
        if ti < 0 {
            self.failAt("AN0001", "unknown annotation: @" + name, use, scope)
            return
        }
        AnnotationType t = self.types.get(ti)
        if name == "Repeatable" {
            if target != "Annotation" {
                self.failAt("AN0011", "@Repeatable only applies to annotation declarations", use, scope)
            }
            if use.kids.length() != 0 {
                self.failAt("AN0011", "@Repeatable takes no arguments", use, scope)
            }
            return
        }
        if target == "" {
            // Nested annotation value: no declaration target.
        } else if !self.listHas(self.allTargets(), target) {
            self.failAt("AN0002", "annotation @" + name + " is not allowed on " + target, use, scope)
            return
        } else if !t.allows(target) {
            self.failAt("AN0002", "annotation @" + name + " is not allowed on " + target, use, scope)
            return
        }
        Int dup = 0
        Int j = 0
        while j < index && j < uses.length() {
            if uses.get(j).text == name {
                dup = dup + 1
            }
            j = j + 1
        }
        if dup > 0 && !t.repeatable {
            self.failAt("AN0003", "duplicate annotation @" + name + " (not @Repeatable)", use, scope)
            return
        }
        if name == "Target" {
            if use.kids.length() == 0 {
                self.failAt("AN0009", "@Target needs at least one target", use, scope)
            }
            Int k = 0
            while k < use.kids.length() {
                AstNode arg = use.kids.get(k)
                String p = ""
                if arg.kids.length() > 0 {
                    p = self.pathOf(arg.kids.get(0))
                }
                if !self.listHas(self.allTargets(), p) {
                    self.failAt("AN0009", "invalid @Target member: " + p, use, scope)
                }
                k = k + 1
            }
            return
        }
        if name == "Retention" {
            if use.kids.length() != 1 {
                self.failAt("AN0010", "invalid @Retention member", use, scope)
            } else {
                AstNode arg = use.kids.get(0)
                String p = ""
                if arg.kids.length() > 0 {
                    p = self.pathOf(arg.kids.get(0))
                }
                if !self.listHas(self.retentionNames(), p) {
                    self.failAt("AN0010", "invalid @Retention member: " + p, use, scope)
                }
            }
            return
        }
        if name == "Deprecated" || name == "ReadOnly" || name == "WriteOnly" ||
           name == "Override" || name == "MustUse" {
            if use.kids.length() != 0 {
                self.failAt("AN0005", "annotation @" + name + " takes no arguments", use, scope)
            }
            return
        }
        if name == "SuppressWarnings" {
            if use.kids.length() == 0 {
                self.warn("AN0015", "@SuppressWarnings needs a diagnostic code", use, scope)
            }
            Int k = 0
            while k < use.kids.length() {
                AstNode arg = use.kids.get(k)
                if arg.kids.length() == 0 || arg.kids.get(0).kind != "String" {
                    self.warn("AN0015", "@SuppressWarnings code must be a String", use, scope)
                } else {
                    String code = self.unquote(arg.kids.get(0).text)
                    if !self.listHas(self.knownCodes(), code) {
                        self.warn("AN0015", "unknown diagnostic code: " + code, use, scope)
                    } else if code == "AN0015" || code == "AN0016" || code == "AN0017" ||
                              code == "AN0018" || code == "AN0019" {
                        self.warn("AN0015", "diagnostic code is not suppressible: " + code, use, scope)
                    }
                }
                k = k + 1
            }
            return
        }
        if use.kids.length() > t.fieldNames.length() {
            self.failAt("AN0005", "too many arguments for @" + name, use, scope)
            return
        }
        Int k = 0
        while k < t.fieldNames.length() {
            if k < use.kids.length() {
                AstNode arg = use.kids.get(k)
                AstNode v = arg.kids.get(0)
                if !self.isConstValue(v) {
                    self.failAt("AN0007", "argument " + str(k + 1) + " of @" + name + " is not a compile-time constant", use, scope)
                } else if !self.accepts(t.fieldTypes.get(k), v) {
                    self.failAt("AN0006", "argument " + str(k + 1) + " of @" + name + " expects " + t.fieldTypes.get(k), use, scope)
                } else if v.kind == "AnnotationUse" {
                    self.validateUse(v, "", v, v.annotations, scope, 0)
                }
            } else if t.fieldRequired.get(k) == "1" {
                self.failAt("AN0004", "missing required argument " + t.fieldNames.get(k) + " for @" + name, use, scope)
            }
            k = k + 1
        }
    }

    Void collectDeprecated() {
        Int i = 0
        while i < self.program.kids.length() {
            AstNode n = self.program.kids.get(i)
            Bool dep = self.hasUse(n, "Deprecated")
            if dep && n.kind == "Func" {
                self.depFuncs.push(n.text)
            }
            if dep && (n.kind == "Class" || n.kind == "Struct" || n.kind == "Enum" || n.kind == "Protocol") {
                self.depTypes.push(n.text)
            }
            if dep && n.kind == "AnnotationDecl" {
                self.depAnnos.push(n.text)
            }
            if dep && n.kind == "TopField" {
                List<String> tf = n.text.split(" ")
                if tf.length() >= 2 {
                    self.depFields.push(tf.get(1))
                }
            }
            if n.kind == "Class" || n.kind == "Struct" || n.kind == "Enum" {
                Int j = 0
                while j < n.kids.length() {
                    AstNode k = n.kids.get(j)
                    if k.kind == "Field" && self.hasUse(k, "ReadOnly") {
                        self.roOwners.push(n.text)
                        List<String> parts = k.text.split(" ")
                        if parts.length() >= 2 {
                            self.roFields.push(parts.get(1))
                        }
                    }
                    if k.kind == "Method" && self.hasUse(k, "Deprecated") {
                        self.depMethods.push(k.text)
                    }
                    if k.kind == "Field" && self.hasUse(k, "Deprecated") {
                        List<String> fp = k.text.split(" ")
                        if fp.length() >= 2 {
                            self.depFields.push(fp.get(1))
                        }
                    }
                    if k.kind == "Ctor" && self.hasUse(k, "Deprecated") {
                        self.depCtors.push(n.text)
                    }
                    if k.kind == "EnumItem" && self.hasUse(k, "Deprecated") {
                        self.depItems.push(n.text + "." + k.text)
                    }
                    j = j + 1
                }
            }
            i = i + 1
        }
    }

    Bool hasUse(AstNode n, String name) {
        Int i = 0
        while i < n.annotations.length() {
            if n.annotations.get(i).text == name {
                return true
            }
            i = i + 1
        }
        return false
    }

    Bool isReadOnlyField(String owner, String field) {
        Int i = 0
        while i < self.roFields.length() {
            if self.roOwners.get(i) == owner && self.roFields.get(i) == field {
                return true
            }
            i = i + 1
        }
        return false
    }

    Void checkDecl(AstNode n, String target) {
        if n.kind == "AnnotationDecl" {
            self.validateAnnotationDecl(n)
            Int i = 0
            while i < n.kids.length() {
                self.checkDecl(n.kids.get(i), "AnnotationField")
                i = i + 1
            }
            return
        }
        if n.kind == "AnnotationField" {
            return
        }
        if n.kind == "AnnotationUse" {
            return
        }
        if n.kind == "AnnotatedExpr" {
            if n.kids.length() > 0 {
                self.validateUse(n.kids.get(0), "Expression", n, n.annotations, n, 0)
            }
            if n.kids.length() > 1 {
                self.checkExpr(n.kids.get(1), n)
            }
            return
        }
        if self.hasError() {
            return
        }
        String t = target
        if n.kind == "Program" {
            t = ""
        } else if n.kind == "Package" {
            t = "Package"
        } else if n.kind == "Class" || n.kind == "Struct" || n.kind == "Enum" || n.kind == "Protocol" {
            t = "Type"
        } else if n.kind == "Func" || n.kind == "Method" || n.kind == "Sig" {
            t = "Method"
        } else if n.kind == "Ctor" {
            t = "Constructor"
        } else if n.kind == "Deinit" {
            t = "Deinit"
        } else if n.kind == "Field" {
            t = "Field"
        } else if n.kind == "Param" {
            t = "Parameter"
        } else if n.kind == "TypeParam" {
            t = "TypeParameter"
        } else if n.kind == "EnumItem" {
            t = "EnumItem"
        } else if n.kind == "Local" || n.kind == "Block" || n.kind == "Return" ||
                  n.kind == "Assign" || n.kind == "ExprStmt" || n.kind == "If" ||
                  n.kind == "ForIn" || n.kind == "ForRange" || n.kind == "While" ||
                  n.kind == "DoWhile" || n.kind == "Switch" || n.kind == "Case" ||
                  n.kind == "Default" || n.kind == "Defer" || n.kind == "Label" ||
                  n.kind == "Throw" || n.kind == "Break" || n.kind == "Continue" ||
                  n.kind == "Goto" {
            t = n.kind
        } else if n.kind == "AnnotationField" {
            return
        }
        if target != "AnnotationField" {
            self.validateUses(n, t, n)
            self.validateTypeUses(n, n)
        }
        if n.kind == "Func" || n.kind == "Method" || n.kind == "Ctor" || n.kind == "Deinit" {
            Int i = 0
            while i < n.kids.length() && !self.hasError() {
                AstNode k = n.kids.get(i)
                if k.kind == "Param" {
                    self.checkDecl(k, "Parameter")
                } else if k.kind == "Block" {
                    self.checkBlock(k, n)
                }
                i = i + 1
            }
            return
        }
        if n.kind == "Class" || n.kind == "Struct" || n.kind == "Enum" || n.kind == "Protocol" {
            Int i = 0
            while i < n.kids.length() && !self.hasError() {
                AstNode k = n.kids.get(i)
                if k.kind == "TypeParams" {
                    Int j = 0
                    while j < k.kids.length() {
                        self.checkDecl(k.kids.get(j), "TypeParameter")
                        j = j + 1
                    }
                } else if k.kind == "Field" || k.kind == "Method" || k.kind == "Ctor" ||
                          k.kind == "Deinit" || k.kind == "EnumItem" || k.kind == "Sig" {
                    self.checkDecl(k, "")
                }
                i = i + 1
            }
            return
        }
        Int i = 0
        while i < n.kids.length() && !self.hasError() {
            AstNode k = n.kids.get(i)
            if k.kind != "AnnotationUse" {
                self.checkDecl(k, "")
            }
            i = i + 1
        }
    }

    Void checkBlock(AstNode block, AstNode owner) {
        Int i = 0
        while i < block.kids.length() && !self.hasError() {
            AstNode st = block.kids.get(i)
            if st.kind == "AnnotationDecl" {
                self.failAt("AN0002", "annotation declaration is only allowed at top level", st, owner)
            } else {
                self.checkDecl(st, st.kind)
                self.checkExpr(st, owner)
            }
            i = i + 1
        }
    }

    Void checkExpr(AstNode n, AstNode owner) {
        if self.hasError() {
            return
        }
        if n.kind == "Call" || n.kind == "MethodCall" {
            String dn = n.text
            Bool isDeinitCall = dn == "deinit" || dn.endsWith(".deinit")
            if isDeinitCall {
                Bool superCall = dn == "super.deinit"
                if n.kind == "MethodCall" && n.kids.length() > 0 {
                    superCall = self.pathOf(n.kids.get(0)) == "super"
                }
                if !superCall {
                    self.fail("SEM-001", "deinit cannot be called explicitly", n)
                    return
                }
            }
        }
        if n.kind == "Call" || n.kind == "GenericCall" {
            if self.listHas(self.depFuncs, n.text) {
                self.warn("AN0014", "use of deprecated function: " + n.text, n, owner)
            }
        }
        if n.kind == "MethodCall" {
            if self.listHas(self.depMethods, n.text) {
                self.warn("AN0014", "use of deprecated method: " + n.text, n, owner)
            }
        }
        if n.kind == "New" {
            if self.listHas(self.depTypes, n.text) {
                self.warn("AN0014", "use of deprecated type: " + n.text, n, owner)
            }
            if self.listHas(self.depCtors, n.text) {
                self.warn("AN0014", "use of deprecated constructor: " + n.text, n, owner)
            }
        }
        if n.kind == "Member" {
            if self.listHas(self.depFields, n.text) {
                self.warn("AN0014", "use of deprecated field: " + n.text, n, owner)
            }
            String mp = self.pathOf(n)
            if self.listHas(self.depItems, mp) {
                self.warn("AN0014", "use of deprecated enum item: " + mp, n, owner)
            }
        }
        if n.kind == "AnnotationUse" {
            if self.listHas(self.depAnnos, n.text) {
                self.warn("AN0014", "use of deprecated annotation: @" + n.text, n, owner)
            }
        }
        Int i = 0
        while i < n.kids.length() {
            self.checkExpr(n.kids.get(i), owner)
            i = i + 1
        }
    }

    String paramTypesOf(AstNode fn) {
        String res = ""
        Int i = 0
        while i < fn.kids.length() {
            AstNode k = fn.kids.get(i)
            if k.kind == "Param" {
                List<String> parts = k.text.split(" ")
                if parts.length() >= 1 {
                    if res != "" {
                        res = res + ","
                    }
                    res = res + parts.get(0)
                }
            }
            i = i + 1
        }
        return res
    }

    String retOf(AstNode fn) {
        Int i = 0
        while i < fn.kids.length() {
            if fn.kids.get(i).kind == "Ret" {
                return fn.kids.get(i).text
            }
            i = i + 1
        }
        return "Unit"
    }

    Bool protocolHasSig(String pname, String mname, String params, String ret) {
        Int i = 0
        while i < self.program.kids.length() {
            AstNode p = self.program.kids.get(i)
            if p.kind == "Protocol" && p.text == pname {
                Int j = 0
                while j < p.kids.length() {
                    AstNode s = p.kids.get(j)
                    if s.kind == "Sig" && s.text == mname && self.paramTypesOf(s) == params && self.retOf(s) == ret {
                        return true
                    }
                    if s.kind == "Extends" {
                        if self.protocolHasSig(s.text, mname, params, ret) {
                            return true
                        }
                    }
                    j = j + 1
                }
            }
            i = i + 1
        }
        return false
    }

    Void checkOverrides() {
        Int i = 0
        while i < self.program.kids.length() && !self.hasError() {
            AstNode c = self.program.kids.get(i)
            if c.kind == "Class" || c.kind == "Struct" {
                Int j = 0
                while j < c.kids.length() && !self.hasError() {
                    AstNode m = c.kids.get(j)
                    if m.kind == "Method" && self.hasUse(m, "Override") {
                        List<String> impls = []
                        Int k = 0
                        while k < c.kids.length() {
                            if c.kids.get(k).kind == "Implements" {
                                impls.push(c.kids.get(k).text)
                            }
                            k = k + 1
                        }
                        Bool found = false
                        k = 0
                        while k < impls.length() {
                            if self.protocolHasSig(impls.get(k), m.text, self.paramTypesOf(m), self.retOf(m)) {
                                found = true
                            }
                            k = k + 1
                        }
                        if !found {
                            self.failAt("AN0013", "@Override method has no matching protocol signature: " + m.text, m, m)
                        }
                    }
                    j = j + 1
                }
            }
            i = i + 1
        }
    }

    String lookupVar(List<String> names, List<String> types, String name) {
        Int i = names.length() - 1
        while i >= 0 {
            if names.get(i) == name {
                return types.get(i)
            }
            i = i - 1
        }
        return ""
    }

    Void popVars(List<String> names, List<String> types, Int mark) {
        while names.length() > mark {
            names.remove(names.length() - 1)
            types.remove(types.length() - 1)
        }
    }

    Void checkReadOnlyIn(AstNode n, String cls, List<String> names, List<String> types, AstNode owner) {
        Int mark = names.length()
        if n.kind == "Local" {
            List<String> parts = n.text.split(" ")
            if parts.length() >= 2 {
                names.push(parts.get(1))
                types.push(parts.get(0))
            }
        }
        if n.kind == "Assign" && n.kids.length() >= 2 {
            AstNode left = n.kids.get(0)
            if left.kind == "Member" && left.kids.length() > 0 {
                AstNode base = left.kids.get(0)
                String ownerType = ""
                if base.kind == "Name" {
                    if base.text == "self" {
                        ownerType = cls
                    } else {
                        ownerType = self.lookupVar(names, types, base.text)
                        if ownerType == "" && self.listHas(self.classNames, base.text) {
                            ownerType = base.text
                        }
                    }
                }
                if ownerType != "" && self.isReadOnlyField(ownerType, left.text) && ownerType != cls {
                    self.failAt("AN0012", "write to @ReadOnly field outside its declaring type: " + ownerType + "." + left.text, left, owner)
                }
            }
        }
        Int i = 0
        while i < n.kids.length() && !self.hasError() {
            self.checkReadOnlyIn(n.kids.get(i), cls, names, types, owner)
            i = i + 1
        }
        self.popVars(names, types, mark)
    }

    Void checkReadOnlyWrites() {
        Int i = 0
        while i < self.program.kids.length() && !self.hasError() {
            AstNode n = self.program.kids.get(i)
            if n.kind == "Class" || n.kind == "Struct" || n.kind == "Enum" {
                self.roCheckMembers(n, n.text)
            }
            if n.kind == "Func" {
                List<String> names = []
                List<String> types = []
                Int k = 0
                while k < n.kids.length() {
                    AstNode p = n.kids.get(k)
                    if p.kind == "Param" {
                        List<String> parts = p.text.split(" ")
                        if parts.length() >= 2 {
                            names.push(parts.get(1))
                            types.push(parts.get(0))
                        }
                    }
                    k = k + 1
                }
                k = 0
                while k < n.kids.length() && !self.hasError() {
                    if n.kids.get(k).kind == "Block" {
                        self.checkReadOnlyIn(n.kids.get(k), "", names, types, n)
                    }
                    k = k + 1
                }
            }
            i = i + 1
        }
    }

    Void roCheckMembers(AstNode c, String cls) {
        Int j = 0
        while j < c.kids.length() && !self.hasError() {
            AstNode m = c.kids.get(j)
            if m.kind == "Method" || m.kind == "Ctor" {
                List<String> names = []
                List<String> types = []
                names.push("self")
                types.push(cls)
                Int k = 0
                while k < m.kids.length() {
                    AstNode p = m.kids.get(k)
                    if p.kind == "Param" {
                        List<String> parts = p.text.split(" ")
                        if parts.length() >= 2 {
                            names.push(parts.get(1))
                            types.push(parts.get(0))
                        }
                    }
                    k = k + 1
                }
                k = 0
                while k < m.kids.length() && !self.hasError() {
                    if m.kids.get(k).kind == "Block" {
                        self.checkReadOnlyIn(m.kids.get(k), cls, names, types, m)
                    }
                    k = k + 1
                }
            }
            j = j + 1
        }
    }

    Void check() {
        self.initBuiltins()
        self.collectTypes()
        if self.hasError() {
            return
        }
        Int i = 0
        while i < self.program.kids.length() && !self.hasError() {
            AstNode n = self.program.kids.get(i)
            if n.kind == "AnnotationDecl" {
                self.validateAnnotationDecl(n)
            }
            i = i + 1
        }
        if self.hasError() {
            return
        }
        self.collectDeprecated()
        i = 0
        while i < self.program.kids.length() && !self.hasError() {
            self.checkDecl(self.program.kids.get(i), "")
            i = i + 1
        }
        if self.hasError() {
            return
        }
        self.checkOverrides()
        if self.hasError() {
            return
        }
        self.checkReadOnlyWrites()
        if self.hasError() {
            return
        }
        i = 0
        while i < self.program.kids.length() && !self.hasError() {
            self.checkExpr(self.program.kids.get(i), self.program.kids.get(i))
            i = i + 1
        }
    }
}

class Checker {
    final String file
    final AstNode program
    final List<String> fnNames
    final List<String> fnRets
    final List<String> fnParams
    final List<String> vars
    final List<String> varTypes
    final List<String> classNames
    final List<String> enumNames
    final List<String> protocolNames
    final List<String> fieldOwners
    final List<String> fieldNames
    final List<String> fieldTypes
    final List<String> methodOwners
    final List<String> methodNames
    final List<String> methodRets
    final List<String> methodParams
    final List<AnnotationDiag> warnings
    final List<AnnotationDiag> errors
    String error
    String errorCode
    Int errorLine
    Int errorCol
    String curRet
    String curClass
    String expectedLambda

    Checker(String file, AstNode program) {
        self.file = file
        self.program = program
        self.fnNames = []
        self.fnRets = []
        self.fnParams = []
        self.vars = []
        self.varTypes = []
        self.classNames = []
        self.enumNames = []
        self.protocolNames = []
        self.fieldOwners = []
        self.fieldNames = []
        self.fieldTypes = []
        self.methodOwners = []
        self.methodNames = []
        self.methodRets = []
        self.methodParams = []
        self.warnings = []
        self.errors = []
        self.error = ""
        self.errorCode = ""
        self.errorLine = 1
        self.errorCol = 1
        self.curRet = "Unit"
        self.curClass = ""
    }

    Bool hasError() {
        return self.error != ""
    }

    // 多诊断的节流闸：报到 8 条就停，避免"未知类型"引发的错误瀑布。
    Bool tooManyErrors() {
        return self.errors.length() >= 8
    }

    Void fail(String code, String msg, AstNode n) {
        // 多诊断：一条不吞后续。首条仍写进 error/errorCode 供旧调用方使用；
        // 上限 32 条，避免一个坏文件刷屏或把后续无穷错误放大。
        if self.errors.length() < 32 {
            self.errors.push(new AnnotationDiag(code, msg, n.line, n.col))
        }
        if self.error == "" {
            self.error = msg
            self.errorCode = code
            self.errorLine = n.line
            self.errorCol = n.col
        }
    }

    Bool isFunctionType(String ty) {
        Int p = ty.indexOf("(")
        return p > 0 && ty.length() > p + 1 && ty.substring(ty.length() - 1, 1) == ")"
    }

    String fnRetType(String ty) {
        Int p = ty.indexOf("(")
        if p > 0 {
            return ty.substring(0, p)
        }
        return "Any"
    }

    List<String> fnParams(String ty) {
        List<String> res = []
        Int p = ty.indexOf("(")
        if p <= 0 || ty.substring(ty.length() - 1, 1) != ")" {
            return res
        }
        String inner = ty.substring(p + 1, ty.length() - p - 2)
        if inner.trim() == "" {
            return res
        }
        List<String> raw = splitTop(inner)
        Int i = 0
        while i < raw.length() {
            res.push(raw.get(i).trim())
            i = i + 1
        }
        return res
    }

    Bool knownType(String ty) {
        if ty.length() > 1 && ty.substring(ty.length() - 1, 1) == "?" {
            return self.knownType(ty.substring(0, ty.length() - 1))
        }
        if ty == "Bytes" {
            return true
        }
        if ty == "AtomicInt" || ty == "AtomicBool" {
            return true
        }
        if ty == "AtomicRef" || ty.indexOf("AtomicRef<") == 0 {
            return true
        }
        if ty == "Channel" || ty.indexOf("Channel<") == 0 {
            return true
        }
        if ty == "Mutex" || ty.indexOf("Mutex<") == 0 {
            return true
        }
        if ty == "Task" || ty.indexOf("Task<") == 0 {
            return true
        }
        if ty == "TaskGroup" || ty == "Context" {
            return true
        }
        if ty == "TaskError" || ty == "CancelledError" {
            return true
        }
        if self.isFunctionType(ty) {
            return true
        }
        if ty == "Int" || ty == "String" || ty == "Bool" ||
            ty == "Unit" || ty == "Char" || ty == "Double" || ty == "Float" ||
            ty == "Long" || ty == "Int64" || ty == "Int32" || ty == "UInt16" || ty == "Int128" || ty == "void" {
            return true
        }
        if self.isListType(ty) {
            return self.knownType(self.elementType(ty))
        }
        if self.isMapType(ty) {
            return self.knownType(self.mapKeyType(ty)) && self.knownType(self.mapValueType(ty))
        }
        if self.isResultType(ty) {
            return self.knownType(self.resultValueType(ty)) && self.knownType(self.resultErrorType(ty))
        }
        if self.isSetType(ty) {
            return self.knownType(self.setElement(ty))
        }
        Int i = 0
        while i < self.classNames.length() {
            if self.classNames.get(i) == ty {
                return true
            }
            i = i + 1
        }
        i = 0
        while i < self.enumNames.length() {
            if self.enumNames.get(i) == ty {
                return true
            }
            i = i + 1
        }
        i = 0
        while i < self.protocolNames.length() {
            if self.protocolNames.get(i) == ty {
                return true
            }
            i = i + 1
        }
        return false
    }

    Bool isListType(String ty) {
        return (ty.length() >= 2 && ty.substring(ty.length() - 2, 2) == "[]") ||
            (ty.length() > 6 && ty.substring(0, 5) == "List<")
    }

    Bool isMapType(String ty) {
        return ty.length() > 5 && ty.substring(0, 4) == "Map<"
    }

    Bool isSetType(String ty) {
        return ty.length() > 5 && ty.substring(0, 4) == "Set<"
    }

    String setElement(String ty) {
        if self.isSetType(ty) {
            return ty.substring(4, ty.length() - 5)
        }
        return "Any"
    }

    String mapInner(String ty) {
        if self.isMapType(ty) {
            return ty.substring(4, ty.length() - 5)
        }
        return ""
    }

    String mapKeyType(String ty) {
        String inner = self.mapInner(ty)
        List<String> parts = splitTop(inner)
        if parts.length() >= 1 {
            return parts.get(0)
        }
        return "Any"
    }

    String mapValueType(String ty) {
        String inner = self.mapInner(ty)
        List<String> parts = splitTop(inner)
        if parts.length() >= 2 {
            return parts.get(1).trim()
        }
        return "Any"
    }

    String elementType(String ty) {
        if ty.length() >= 2 && ty.substring(ty.length() - 2, 2) == "[]" {
            return ty.substring(0, ty.length() - 2)
        }
        if ty.length() > 6 && ty.substring(0, 5) == "List<" {
            return ty.substring(5, ty.length() - 6)
        }
        return "Any"
    }

    Bool isResultType(String ty) {
        return ty.length() > 8 && ty.substring(0, 7) == "Result<"
    }

    Bool isMutexType(String ty) {
        return ty == "Mutex" || ty.indexOf("Mutex<") == 0
    }

    String mutexElement(String ty) {
        if ty.length() > 7 && ty.indexOf("Mutex<") == 0 {
            return ty.substring(6, ty.length() - 7)
        }
        return "Int"
    }

    Bool isTaskType(String ty) {
        return ty == "Task" || ty.indexOf("Task<") == 0
    }

    String taskElement(String ty) {
        if ty.length() > 6 && ty.indexOf("Task<") == 0 {
            return ty.substring(5, ty.length() - 6)
        }
        return "Int"
    }

    String resultValueType(String ty) {
        String inner = ""
        if self.isResultType(ty) {
            inner = ty.substring(7, ty.length() - 8)
        }
        List<String> parts = splitTop(inner)
        if parts.length() >= 1 {
            return parts.get(0).trim()
        }
        return "Any"
    }

    String resultErrorType(String ty) {
        String inner = ""
        if self.isResultType(ty) {
            inner = ty.substring(7, ty.length() - 8)
        }
        List<String> parts = splitTop(inner)
        if parts.length() >= 2 {
            return parts.get(1).trim()
        }
        return "Any"
    }

    String demangleType(String ty) {
        Int u = ty.indexOf("__")
        if u < 0 {
            return ty
        }
        String base = ty.substring(0, u)
        String rest = ty.substring(u + 2, ty.length() - u - 2)
        if rest.length() > 0 && rest.substring(rest.length() - 1, 1) == "_" {
            rest = rest.substring(0, rest.length() - 1)
        }
        if rest == "" {
            return ty
        }
        List<String> parts = rest.split("_")
        String joined = ""
        Int i = 0
        while i < parts.length() {
            if parts.get(i) != "" {
                if joined != "" { joined = joined + "," }
                joined = joined + parts.get(i)
            }
            i = i + 1
        }
        return base + "<" + joined + ">"
    }

    Bool sameType(String a, String b) {
        if a == b {
            return true
        }
        String da = self.demangleType(a)
        String db = self.demangleType(b)
        if da != a || db != b {
            return self.sameType(da, db)
        }
        if b == "Null" && (a == "Any" || (a.length() > 1 && a.substring(a.length() - 1, 1) == "?")) {
            return true
        }
        if a == "Null" && (b == "Any" || (b.length() > 1 && b.substring(b.length() - 1, 1) == "?")) {
            return true
        }
        if self.isListType(a) && self.isListType(b) {
            return self.sameType(self.elementType(a), self.elementType(b))
        }
        if (a == "Int" || a == "Int32" || a == "Int64" || a == "Long") &&
           (b == "Int" || b == "Int32" || b == "Int64" || b == "Long") {
            return true
        }
        if (a == "Float" || a == "Double") && (b == "Float" || b == "Double") {
            return true
        }
        return false
    }

    String typeMangle(String ty) {
        String res = ""
        Int i = 0
        while i < ty.length() {
            String c = ty.substring(i, 1)
            String alpha = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz_"
            if alpha.indexOf(c) >= 0 {
                res = res + c
            } else {
                res = res + "_"
            }
            i = i + 1
        }
        return res
    }

    String entryClassName(String keyTy, String valTy) {
        return "Entry__" + self.typeMangle(keyTy) + "_" + self.typeMangle(valTy)
    }

    Bool classIsA(String actual, String target) {
        Int i = 0
        while i < self.program.kids.length() {
            AstNode c = self.program.kids.get(i)
            if (c.kind == "Class" || c.kind == "Struct") && c.text == actual {
                Int j = 0
                while j < c.kids.length() {
                    AstNode k = c.kids.get(j)
                    if k.kind == "Base" {
                        if k.text == target {
                            return true
                        }
                        return self.classIsA(k.text, target)
                    }
                    j = j + 1
                }
            }
            i = i + 1
        }
        return false
    }

    Bool isAssignable(String target, String actual) {
        if self.sameType(target, actual) {
            return true
        }
        if target == "Any" || actual == "Any" || target == "Error" || actual == "Error" {
            return true
        }
        if target == "Int128" && (actual == "Int" || actual == "Int32" || actual == "Int64" || actual == "Long") {
            return true
        }
        if actual == "Null" {
            // 句柄/引用型 API 允许显式 null（例如无取消上下文 readResource(null, ...)）。
            if target == "Context" || target == "Bytes" || target == "String" ||
               target == "TaskGroup" || self.isMutexType(target) || self.isTaskType(target) ||
               target.indexOf("Channel<") == 0 || self.findClass(target) >= 0 ||
               self.isProtocolName(target) || self.isListType(target) || self.isMapType(target) || self.isSetType(target) {
                return true
            }
        }
        if target.length() > 1 && target.substring(target.length() - 1, 1) == "?" {
            String base = target.substring(0, target.length() - 1)
            if actual == "Null" || self.isAssignable(base, actual) {
                return true
            }
        }
        Int ci = self.findClass(actual)
        if ci >= 0 {
            if self.classIsA(actual, target) {
                return true
            }
            Int i = 0
            while i < self.program.kids.length() {
                AstNode c = self.program.kids.get(i)
                if (c.kind == "Class" || c.kind == "Struct") && c.text == actual {
                    Int j = 0
                    while j < c.kids.length() {
                        AstNode k = c.kids.get(j)
                        if k.kind == "Implements" && k.text == target {
                            return true
                        }
                        j = j + 1
                    }
                }
                i = i + 1
            }
        }
        return false
    }

    Int findFn(String name) {
        Int i = 0
        while i < self.fnNames.length() {
            if self.fnNames.get(i) == name {
                return i
            }
            i = i + 1
        }
        return -1
    }

    Int findVar(String name) {
        Int i = self.vars.length() - 1
        while i >= 0 {
            if self.vars.get(i) == name {
                return i
            }
            i = i - 1
        }
        return -1
    }

    Int findClass(String name) {
        Int i = 0
        while i < self.classNames.length() {
            if self.classNames.get(i) == name {
                return i
            }
            i = i + 1
        }
        return -1
    }

    Int findField(String cls, String name) {
        Int i = 0
        while i < self.fieldNames.length() {
            if self.fieldOwners.get(i) == cls && self.fieldNames.get(i) == name {
                return i
            }
            i = i + 1
        }
        return -1
    }

    Int findMethod(String cls, String name) {
        Int i = 0
        while i < self.methodNames.length() {
            if self.methodOwners.get(i) == cls && self.methodNames.get(i) == name {
                return i
            }
            i = i + 1
        }
        return -1
    }

    String retOf(AstNode fn) {
        Int i = 0
        while i < fn.kids.length() {
            AstNode k = fn.kids.get(i)
            if k.kind == "Ret" {
                return k.text
            }
            i = i + 1
        }
        return "Unit"
    }

    String paramTypes(AstNode fn) {
        String b = ""
        Int i = 0
        while i < fn.kids.length() {
            AstNode k = fn.kids.get(i)
            if k.kind == "Param" {
                List<String> parts = k.text.split(" ")
                if parts.length() > 0 {
                    if b != "" {
                        b = b + ","
                    }
                    b = b + parts.get(0)
                }
            }
            i = i + 1
        }
        return b
    }

    Void collect() {
        Int i = 0
        while i < self.program.kids.length() {
            AstNode n = self.program.kids.get(i)
            if n.kind == "Func" {
                if hasTypeParams(n) {
                    i = i + 1
                    continue
                }
                Int old = self.findFn(n.text)
                if old >= 0 {
                    self.fail("SEM-002", "duplicate function: " + n.text, n)
                } else {
                    String rt = self.retOf(n)
                    self.fnNames.push(n.text)
                    self.fnRets.push(rt)
                    self.fnParams.push(self.paramTypes(n))
                }
            }
            if n.kind == "TopField" {
                List<String> parts = n.text.split(" ")
                if parts.length() >= 2 {
                    self.vars.push(parts.get(1))
                    self.varTypes.push(parts.get(0))
                }
            }
            if n.kind == "Enum" {
                self.enumNames.push(n.text)
                if self.isDataEnum(n.text) {
                    if self.findClass(n.text) < 0 {
                        self.classNames.push(n.text)
                    }
                    Int dj = 0
                    while dj < n.kids.length() {
                        AstNode dk = n.kids.get(dj)
                        if dk.kind == "Field" {
                            List<String> dparts = dk.text.split(" ")
                            if dparts.length() >= 2 {
                                self.fieldOwners.push(n.text)
                                self.fieldNames.push(dparts.get(1))
                                self.fieldTypes.push(dparts.get(0))
                            }
                        }
                        if dk.kind == "Method" {
                            self.methodOwners.push(n.text)
                            self.methodNames.push(dk.text)
                            self.methodRets.push(self.retOf(dk))
                            self.methodParams.push(self.paramTypes(dk))
                        }
                        dj = dj + 1
                    }
                }
            }
            if n.kind == "Protocol" {
                self.protocolNames.push(n.text)
            }
            if (n.kind == "Class" || n.kind == "Struct") && !hasTypeParams(n) {
                if self.findClass(n.text) >= 0 {
                    self.fail("SEM-002", "duplicate class: " + n.text, n)
                } else {
                    self.classNames.push(n.text)
                    Int j = 0
                    while j < n.kids.length() {
                        AstNode k = n.kids.get(j)
                        if k.kind == "Field" {
                            List<String> parts = k.text.split(" ")
                            if parts.length() >= 2 {
                                self.fieldOwners.push(n.text)
                                self.fieldNames.push(parts.get(1))
                                self.fieldTypes.push(parts.get(0))
                            }
                        }
                        if k.kind == "Method" {
                            Int dup = self.findMethod(n.text, k.text)
                            if dup >= 0 {
                                self.fail("SEM-002", "duplicate method: " + k.text, k)
                            } else {
                                self.methodOwners.push(n.text)
                                self.methodNames.push(k.text)
                                self.methodRets.push(self.retOf(k))
                                self.methodParams.push(self.paramTypes(k))
                            }
                        }
                        j = j + 1
                    }
                }
            }
            i = i + 1
        }
    }

    Void addVar(String ty, String name, AstNode where) {
        if self.findVar(name) >= 0 {
            self.fail("SEM-002", "duplicate variable: " + name, where)
            return
        }
        self.vars.push(name)
        self.varTypes.push(ty)
    }

    Void popTo(Int mark) {
        while self.vars.length() > mark {
            self.vars.remove(self.vars.length() - 1)
            self.varTypes.remove(self.varTypes.length() - 1)
        }
    }

    Bool isEmptyArray(AstNode n) {
        return n.kind == "ArrayLit" && n.kids.length() == 0
    }

    Bool isEmptyMap(AstNode n) {
        return n.kind == "MapLit" && n.kids.length() == 0
    }

    Bool intFits32(String text) {
        if text.length() < 10 { return true }
        if text.length() > 10 { return false }
        return text.substring(0, 1) == "1"
    }

    Void checkIsTargets(AstNode n) {
        if self.hasError() {
            return
        }
        if n.kind == "Is" {
            String target = simpleTypeUseName(n.text)
            if target != "Any" && !self.knownType(target) {
                self.fail("SEM-005", "unknown type in is: " + n.text, n)
                return
            }
            if target == "Unit" || target == "void" || self.isFunctionType(target) {
                self.fail("SEM-005", "is does not support target type: " + n.text, n)
                return
            }
        }
        Int i = 0
        while i < n.kids.length() && !self.hasError() {
            self.checkIsTargets(n.kids.get(i))
            i = i + 1
        }
    }

    Void check() {
        AnnotationChecker ann = new AnnotationChecker(self.file, self.program)
        ann.check()
        Int ai = 0
        while ai < ann.warnings.length() {
            self.warnings.push(ann.warnings.get(ai))
            ai = ai + 1
        }
        if ann.hasError() {
            self.error = ann.error
            self.errorCode = ann.errorCode
            self.errorLine = ann.errorLine
            self.errorCol = ann.errorCol
            // 注解阶段（AN####）的诊断也要进统一列表，否则 CLI 只打印 errors 时会漏掉。
            self.errors.push(new AnnotationDiag(ann.errorCode, ann.error, ann.errorLine, ann.errorCol))
            return
        }
        self.collect()
        Int i = 0
        while i < self.program.kids.length() && !self.tooManyErrors() {
            AstNode n = self.program.kids.get(i)
            if n.kind == "Func" {
                self.checkFunc(n)
            }
            if ((n.kind == "Class" || n.kind == "Struct") && !hasTypeParams(n)) ||
               (n.kind == "Enum" && self.isDataEnum(n.text)) {
                self.checkClass(n)
            }
            i = i + 1
        }
        if self.tooManyErrors() {
            return
        }
        self.checkIsTargets(self.program)
    }

    Void checkClass(AstNode cls) {
        self.curClass = cls.text
        Int deinitCount = 0
        Int i = 0
        while i < cls.kids.length() && !self.tooManyErrors() {
            AstNode k = cls.kids.get(i)
            if k.kind == "Deinit" {
                deinitCount = deinitCount + 1
                if deinitCount > 1 {
                    self.fail("SEM-001", "duplicate deinit in " + cls.text, k)
                }
            }
            if k.kind == "Field" {
                List<String> parts = k.text.split(" ")
                if parts.length() >= 2 {
                    if !self.knownType(parts.get(0)) {
                        self.fail("SEM-005", "unknown field type: " + parts.get(0), k)
                    }
                    if k.kids.length() > 0 {
                        String it = self.typeOf(k.kids.get(0))
                        if it != "Error" && !self.sameType(parts.get(0), it) && !(self.isEmptyArray(k.kids.get(0)) && self.isListType(parts.get(0))) {
                            self.fail("SEM-003", "field " + parts.get(1) + " expects " + parts.get(0) + ", got " + it, k)
                        }
                    }
                }
            }
            if k.kind == "Method" || k.kind == "Ctor" || k.kind == "Deinit" {
                self.checkFunc(k)
            }
            i = i + 1
        }
        self.curClass = ""
    }

    Void checkFunc(AstNode fn) {
        if fn.kind == "Ctor" || fn.kind == "Deinit" {
            self.curRet = "Unit"
        } else if fn.kind == "Method" {
            self.curRet = self.retOf(fn)
        } else {
            Int idx = self.findFn(fn.text)
            if idx < 0 {
                return
            }
            self.curRet = self.fnRets.get(idx)
        }
        Int mark = self.vars.length()
        Int i = 0
        while i < fn.kids.length() && !self.tooManyErrors() {
            AstNode k = fn.kids.get(i)
            if k.kind == "Param" {
                List<String> parts = k.text.split(" ")
                if parts.length() < 2 {
                    self.fail("SEM-005", "malformed parameter", k)
                } else {
                    String ty = parts.get(0)
                    String name = parts.get(1)
                    if !self.knownType(ty) {
                        self.fail("SEM-005", "unknown type: " + ty, k)
                    } else {
                        self.addVar(ty, name, k)
                    }
                }
            } else if k.kind == "Block" {
                self.checkBlock(k)
            }
            i = i + 1
        }
        self.popTo(mark)
    }

    Void checkBlock(AstNode block) {
        Int mark = self.vars.length()
        Int i = 0
        while i < block.kids.length() && !self.tooManyErrors() {
            self.checkStmt(block.kids.get(i))
            i = i + 1
        }
        self.popTo(mark)
    }

    Void checkStmt(AstNode st) {
        if st.kind == "Break" || st.kind == "Continue" || st.kind == "Goto" {
            return
        }
        if st.kind == "Label" {
            if st.kids.length() > 0 {
                self.checkStmt(st.kids.get(0))
            }
            return
        }
        if st.kind == "Throw" {
            if st.kids.length() > 0 {
                self.typeOf(st.kids.get(0))
            }
            return
        }
        if st.kind == "Assign" {
            if st.kids.length() < 2 {
                self.fail("SEM-005", "malformed assignment", st)
                return
            }
            String lt = self.typeOf(st.kids.get(0))
            String rt = self.typeOf(st.kids.get(1))
            Bool emptyMap = self.isEmptyMap(st.kids.get(1)) && self.isMapType(lt)
            if lt != "Error" && rt != "Error" && !self.isAssignable(lt, rt) && !(self.isEmptyArray(st.kids.get(1)) && (self.isListType(lt) || self.isSetType(lt))) && !emptyMap {
                self.fail("SEM-003", "assignment " + lt + " = " + rt, st)
            }
            return
        }
        if st.kind == "Defer" {
            if st.kids.length() > 0 {
                self.checkStmt(st.kids.get(0))
            }
            return
        }
        if st.kind == "ForIn" {
            if st.kids.length() < 2 {
                self.fail("SEM-005", "malformed for-in", st)
                return
            }
            String at = self.typeOf(st.kids.get(0))
            if at != "Error" && self.elementType(at) == "Any" {
                self.fail("SEM-003", "for-in expects array, got " + at, st)
                return
            }
            Int mark = self.vars.length()
            self.addVar(self.elementType(at), st.text, st)
            self.checkBlock(st.kids.get(1))
            self.popTo(mark)
            return
        }
        if st.kind == "Switch" {
            if st.kids.length() < 2 {
                self.fail("SEM-005", "malformed switch", st)
                return
            }
            String vt = self.typeOf(st.kids.get(0))
            if vt == "Error" {
                return
            }
            if vt == "Double" || self.isResultType(vt) {
                self.fail("SEM-003", "unsupported switch value type: " + vt, st)
                return
            }
            Int si = 1
            Bool hasDefault = false
            List<String> covered = []
            while si < st.kids.length() && !self.tooManyErrors() {
                AstNode clause = st.kids.get(si)
                if clause.kind == "Case" {
                    if clause.kids.length() < 2 {
                        self.fail("SEM-005", "malformed case", clause)
                        return
                    }
                    String ct = self.typeOf(clause.kids.get(0))
                    if ct != "Error" && !self.sameType(vt, ct) {
                        self.fail("SEM-003", "case type " + ct + " does not match switch " + vt, clause)
                        return
                    }
                    String item = self.enumCaseItem(clause.kids.get(0), vt)
                    if item != "" {
                        covered.push(item)
                    }
                    self.checkBlock(clause.kids.get(1))
                } else if clause.kind == "Default" {
                    hasDefault = true
                    if clause.kids.length() > 0 {
                        self.checkBlock(clause.kids.get(0))
                    }
                }
                si = si + 1
            }
            if !hasDefault && vt != "Error" {
                List<String> all = self.enumItems(vt)
                if all.length() > 0 {
                    Int ei = 0
                    while ei < all.length() {
                        Bool found = false
                        Int ci = 0
                        while ci < covered.length() {
                            if covered.get(ci) == all.get(ei) {
                                found = true
                            }
                            ci = ci + 1
                        }
                        if !found {
                            self.fail("SEM-003", "non-exhaustive enum switch: missing " + all.get(ei), st)
                            return
                        }
                        ei = ei + 1
                    }
                }
            }
            return
        }
        if st.kind == "ForRange" {
            if st.kids.length() < 3 {
                self.fail("SEM-005", "malformed for-range", st)
                return
            }
            String a = self.typeOf(st.kids.get(0))
            String b = self.typeOf(st.kids.get(1))
            if a != "Error" && a != "Int" {
                self.fail("SEM-003", "for-range lower bound must be Int, got " + a, st)
                return
            }
            if b != "Error" && b != "Int" {
                self.fail("SEM-003", "for-range upper bound must be Int, got " + b, st)
                return
            }
            Int mark = self.vars.length()
            Int sp = st.text.indexOf(" ")
            self.addVar("Int", st.text.substring(sp + 1, st.text.length() - sp - 1), st)
            self.checkBlock(st.kids.get(2))
            self.popTo(mark)
            return
        }
        if st.kind == "DoWhile" {
            if st.kids.length() < 2 {
                self.fail("SEM-005", "malformed do-while", st)
                return
            }
            self.checkBlock(st.kids.get(0))
            String c = self.typeOf(st.kids.get(1))
            if c != "Error" && c != "Bool" {
                self.fail("SEM-003", "do-while condition must be Bool, got " + c, st)
            }
            return
        }
        if st.kind == "Local" {
            List<String> parts = st.text.split(" ")
            if parts.length() < 2 {
                self.fail("SEM-005", "malformed local declaration", st)
                return
            }
            String ty = parts.get(0)
            String name = parts.get(1)
            if !self.knownType(ty) {
                self.fail("SEM-005", "unknown type: " + ty, st)
                return
            }
            self.addVar(ty, name, st)
            if st.kids.length() > 0 {
                String it = ""
                if st.kids.get(0).kind == "Lambda" {
                    String oldExp = self.expectedLambda
                    self.expectedLambda = ty
                    it = self.typeOf(st.kids.get(0))
                    self.expectedLambda = oldExp
                } else {
                    it = self.typeOf(st.kids.get(0))
                }
                String setElemType = self.setElement(ty)
                Bool setLit = self.isSetType(ty) && st.kids.get(0).kind == "ArrayLit" &&
                    (self.elementType(it) == setElemType || (setElemType == "Long" && self.elementType(it) == "Int"))
                Bool emptyMap = self.isEmptyMap(st.kids.get(0)) && self.isMapType(ty)
                if it != "Error" && !self.isAssignable(ty, it) && !(self.isEmptyArray(st.kids.get(0)) && (self.isListType(ty) || self.isSetType(ty))) && !setLit && !emptyMap {
                    self.fail("SEM-003", "cannot initialize " + ty + " with " + it, st)
                }
            }
            return
        }
        if st.kind == "Return" {
            if st.kids.length() == 0 {
                if self.curRet != "Unit" && self.curRet != "Void" && self.curRet != "void" {
                    self.fail("SEM-003", "return value required, got Unit", st)
                }
            } else {
                String t = self.argType(st.kids.get(0), self.curRet)
                if t != "Error" && !self.isAssignable(self.curRet, t) {
                    self.fail("SEM-003", "return type " + self.curRet + ", got " + t, st)
                }
            }
            return
        }
        if st.kind == "ExprStmt" {
            if st.kids.length() > 0 {
                self.typeOf(st.kids.get(0))
            }
            return
        }
        if st.kind == "If" {
            if st.kids.length() >= 1 {
                String c = self.typeOf(st.kids.get(0))
                if c != "Error" && c != "Bool" {
                    self.fail("SEM-003", "if condition must be Bool, got " + c, st)
                }
            }
            if st.kids.length() >= 2 {
                self.checkBlock(st.kids.get(1))
            }
            if st.kids.length() >= 3 {
                self.checkBlock(st.kids.get(2))
            }
            return
        }
        if st.kind == "While" {
            if st.kids.length() >= 1 {
                String c = self.typeOf(st.kids.get(0))
                if c != "Error" && c != "Bool" {
                    self.fail("SEM-003", "while condition must be Bool, got " + c, st)
                }
            }
            if st.kids.length() >= 2 {
                self.checkBlock(st.kids.get(1))
            }
            return
        }
        if st.kind == "Block" {
            self.checkBlock(st)
        }
    }

    Bool isClass(String name) {
        Int i = 0
        while i < self.program.kids.length() {
            AstNode n = self.program.kids.get(i)
            if (n.kind == "Class" || n.kind == "Struct") && n.text == name {
                return true
            }
            if n.kind == "Enum" && n.text == name {
                Int j = 0
                while j < n.kids.length() {
                    if n.kids.get(j).kind == "Data" {
                        return true
                    }
                    j = j + 1
                }
            }
            i = i + 1
        }
        return false
    }

    Bool isDataEnum(String name) {
        Int i = 0
        while i < self.program.kids.length() {
            AstNode n = self.program.kids.get(i)
            if n.kind == "Enum" && n.text == name {
                Int j = 0
                while j < n.kids.length() {
                    if n.kids.get(j).kind == "Data" {
                        return true
                    }
                    j = j + 1
                }
            }
            i = i + 1
        }
        return false
    }

    String protocolRet(String pname, String mname) {
        Int i = 0
        while i < self.program.kids.length() {
            AstNode p = self.program.kids.get(i)
            if p.kind == "Protocol" && p.text == pname {
                Int j = 0
                while j < p.kids.length() {
                    AstNode sig = p.kids.get(j)
                    if sig.kind == "Sig" && sig.text == mname {
                        Int k = 0
                        while k < sig.kids.length() {
                            if sig.kids.get(k).kind == "Ret" {
                                return sig.kids.get(k).text
                            }
                            k = k + 1
                        }
                    }
                    j = j + 1
                }
            }
            i = i + 1
        }
        return "Any"
    }

    String protocolParams(String pname, String mname) {
        Int i = 0
        while i < self.program.kids.length() {
            AstNode p = self.program.kids.get(i)
            if p.kind == "Protocol" && p.text == pname {
                Int j = 0
                while j < p.kids.length() {
                    AstNode sig = p.kids.get(j)
                    if sig.kind == "Sig" && sig.text == mname {
                        String res = ""
                        Int k = 0
                        while k < sig.kids.length() {
                            AstNode q = sig.kids.get(k)
                            if q.kind == "Param" {
                                List<String> ps = q.text.split(" ")
                                if ps.length() > 0 {
                                    if res != "" {
                                        res = res + ","
                                    }
                                    res = res + ps.get(0)
                                }
                            }
                            k = k + 1
                        }
                        return res
                    }
                    j = j + 1
                }
            }
            i = i + 1
        }
        return ""
    }

    Bool isProtocolName(String name) {
        Int i = 0
        while i < self.protocolNames.length() {
            if self.protocolNames.get(i) == name {
                return true
            }
            i = i + 1
        }
        return false
    }

    List<String> enumItems(String name) {
        List<String> res = []
        Int i = 0
        while i < self.program.kids.length() {
            AstNode n = self.program.kids.get(i)
            if n.kind == "Enum" && n.text == name {
                Int j = 0
                while j < n.kids.length() {
                    AstNode it = n.kids.get(j)
                    if it.kind == "EnumItem" {
                        res.push(it.text)
                    }
                    j = j + 1
                }
            }
            i = i + 1
        }
        return res
    }

    String enumCaseItem(AstNode n, String enumName) {
        if n.kind != "Member" || n.kids.length() == 0 {
            return ""
        }
        if self.typeOf(n) != enumName {
            return ""
        }
        return n.text
    }

    AstNode classNode(String name) {
        Int i = 0
        while i < self.program.kids.length() {
            AstNode n = self.program.kids.get(i)
            if ((n.kind == "Class" || n.kind == "Struct") && n.text == name) ||
               (n.kind == "Enum" && n.text == name && self.isDataEnum(name)) {
                return n
            }
            i = i + 1
        }
        return new AstNode("error", name, 1, 1)
    }

    String curFieldType(String fname) {
        if self.curClass == "" {
            return "Any"
        }
        Int fi = self.findField(self.curClass, fname)
        if fi >= 0 {
            return self.fieldTypes.get(fi)
        }
        return "Any"
    }

    String pathType(String path) {
        Int dot = path.indexOf(".")
        if dot < 0 {
            if path == "self" {
                return self.curClass
            }
            if path == "Bytes" {
                return "Bytes"
            }
            if self.findClass(path) >= 0 {
                return path
            }
            Int vi = self.findVar(path)
            if vi >= 0 {
                return self.varTypes.get(vi)
            }
            String ft = self.curFieldType(path)
            if ft != "Any" {
                return ft
            }
            return "Any"
        }
        String head = path.substring(0, dot)
        String rest = path.substring(dot + 1, path.length() - dot - 1)
        String bt = self.pathType(head)
        while bt != "Any" && rest.length() > 0 {
            Int d = rest.indexOf(".")
            String seg = rest
            if d >= 0 {
                seg = rest.substring(0, d)
                rest = rest.substring(d + 1, rest.length() - d - 1)
            } else {
                rest = ""
            }
            bt = self.fieldType(bt, seg)
        }
        return bt
    }


    String fieldType(String cls, String fname) {
        AstNode c = self.classNode(cls)
        Int i = 0
        while i < c.kids.length() {
            AstNode k = c.kids.get(i)
            if k.kind == "Field" {
                List<String> parts = k.text.split(" ")
                if parts.length() >= 2 && parts.get(1) == fname {
                    return parts.get(0)
                }
            }
            i = i + 1
        }
        return "Any"
    }

    Bool isStaticMethod(String cls, String mname) {
        AstNode c = self.classNode(cls)
        Int i = 0
        while i < c.kids.length() {
            AstNode k = c.kids.get(i)
            if k.kind == "Method" && k.text == mname {
                Int j = 0
                while j < k.kids.length() {
                    if k.kids.get(j).kind == "Static" {
                        return true
                    }
                    j = j + 1
                }
            }
            i = i + 1
        }
        return false
    }

    Bool methodStatic(AstNode m) {
        Int i = 0
        while i < m.kids.length() {
            if m.kids.get(i).kind == "Static" {
                return true
            }
            i = i + 1
        }
        return false
    }

    String methodRet(String cls, String mname) {
        AstNode c = self.classNode(cls)
        Int i = 0
        while i < c.kids.length() {
            AstNode k = c.kids.get(i)
            if k.kind == "Method" && k.text == mname {
                String r = self.retOf(k)
                return r
            }
            i = i + 1
        }
        return "Any"
    }

    Bool isGenericResult(String ty) {
        return self.isResult(ty) && ty != "Result<Int,String>"
    }

    String resultInitField(String ty, String val) {
        String vt = self.resultValue(ty)
        if vt == "Int" || vt == "Int32" || vt == "Int64" || vt == "Long" || vt == "Bool" || vt == "Char" {
            return ".i = (int64_t)(" + val + ")"
        }
        if vt == "Double" {
            return ".d = (double)(" + val + ")"
        }
        if vt == "Int128" {
            return ".q = (__int128)(" + val + ")"
        }
        if vt == "String" {
            return ".s = (rt_string *)(" + val + ")"
        }
        if vt.startsWith("Result<") {
            return ".p = xn_box_result(" + val + ")"
        }
        return ".p = (void *)(" + val + ")"
    }

    String resultValueExpr(String ty, String bv) {
        String vt = self.resultValue(ty)
        if vt == "Int" || vt == "Int32" || vt == "Int64" || vt == "Long" || vt == "Bool" || vt == "Char" {
            return "(" + bv + ").i"
        }
        if vt == "Double" {
            return "(" + bv + ").d"
        }
        if vt == "Int128" {
            return "(" + bv + ").q"
        }
        if vt == "String" {
            return "(" + bv + ").s"
        }
        if vt == "Result<Int,String>" {
            return "(*(xn_Result_Int_String *)(" + bv + ").p)"
        }
        if vt.startsWith("Result<") {
            return "(*(xn_Result *)(" + bv + ").p)"
        }
        return "(" + bv + ").p"
    }

    Bool isResult(String ty) {
        return ty.length() > 8 && ty.substring(0, 7) == "Result<"
    }

    String resultValue(String ty) {
        String inner = ty.substring(7, ty.length() - 8)
        List<String> parts = splitTop(inner)
        if parts.length() >= 1 {
            return parts.get(0).trim()
        }
        return "Any"
    }

    String typeOf(AstNode n) {
        if n.kind == "Int" {
            return "Int"
        }
        if n.kind == "Long" {
            return "Long"
        }
        if n.kind == "Double" {
            return "Double"
        }
        if n.kind == "String" {
            return "String"
        }
        if n.kind == "Null" {
            return "Null"
        }
        if n.kind == "Char" {
            return "Char"
        }
        if n.kind == "Bool" {
            return "Bool"
        }
        if n.kind == "Ternary" {
            if n.kids.length() < 3 {
                return "Any"
            }
            return self.typeOf(n.kids.get(1))
        }
        if n.kind == "Cast" {
            return n.text
        }
        if n.kind == "Is" {
            return "Bool"
        }
        if n.kind == "Unary" {
            if n.kids.length() == 0 {
                return "Any"
            }
            if n.text == "!" {
                return "Bool"
            }
            return self.typeOf(n.kids.get(0))
        }
        if n.kind == "Try" {
            if n.kids.length() == 0 {
                return "Any"
            }
            String ct = self.typeOf(n.kids.get(0))
            return self.resultValueType(ct)
        }
        if n.kind == "ArrayLit" {
            if n.kids.length() == 0 {
                return "Int[]"
            }
            return self.typeOf(n.kids.get(0)) + "[]"
        }
        if n.kind == "MapLit" {
            if n.kids.length() >= 2 {
                return "Map<" + self.typeOf(n.kids.get(0)) + "," + self.typeOf(n.kids.get(1)) + ">"
            }
            return "Map<String,Int>"
        }
        if n.kind == "Index" {
            if n.kids.length() < 2 {
                return "Any"
            }
            String bt = self.typeOf(n.kids.get(0))
            if bt == "Error" {
                return "Error"
            }
            if self.isMapType(bt) {
                return self.mapValueType(bt)
            }
            return self.elementType(bt)
        }
        if n.kind == "Lambda" {
            String ft = self.expectedLambda
            if ft == "" {
                return "Any"
            }
            Int mark = self.vars.length()
            Int i = 0
            while i < n.kids.length() {
                AstNode p = n.kids.get(i)
                if p.kind == "Param" {
                    List<String> pp = p.text.split(" ")
                    if pp.length() >= 2 {
                        self.addVar(pp.get(0), pp.get(1), p)
                    }
                }
                i = i + 1
            }
            String oldRet = self.curRet
            self.curRet = self.fnRetType(ft)
            i = 0
            while i < n.kids.length() {
                if n.kids.get(i).kind == "Block" {
                    self.checkBlock(n.kids.get(i))
                }
                i = i + 1
            }
            self.curRet = oldRet
            self.popTo(mark)
            return ft
        }
        if n.kind == "New" {
            if !self.knownType(n.text) {
                self.fail("SEM-005", "unknown class: " + n.text, n)
                return "Error"
            }
            if self.isDataEnum(n.text) {
                self.fail("SEM-005", "new is not allowed for data enum: " + n.text, n)
                return "Error"
            }
            return n.text
        }
        if n.kind == "Name" {
            if n.text == "self" && self.curClass != "" {
                return self.curClass
            }
            Int eni = 0
            while eni < self.enumNames.length() {
                if self.enumNames.get(eni) == n.text {
                    return n.text
                }
                eni = eni + 1
            }
            Int idx = self.findVar(n.text)
            if idx < 0 {
                String ft = self.curFieldType(n.text)
                if ft != "Any" {
                    return ft
                }
                self.fail("SEM-001", "undefined symbol: " + n.text, n)
                return "Error"
            }
            return self.varTypes.get(idx)
        }
        if n.kind == "Binary" {
            String lt = self.typeOf(n.kids.get(0))
            String rt = self.typeOf(n.kids.get(1))
            if lt == "Error" || rt == "Error" {
                return "Error"
            }
            if n.text == "==" || n.text == "!=" || n.text == "<" ||
                n.text == "<=" || n.text == ">" || n.text == ">=" ||
                n.text == "&&" || n.text == "||" {
                return "Bool"
            }
            if n.text == "+" && lt == "String" && rt == "String" {
                return "String"
            }
            if (lt == "Double" || rt == "Double" || lt == "Float" || rt == "Float") && n.text != "%" {
                if (lt == "Double" || lt == "Float" || lt == "Int") && (rt == "Double" || rt == "Float" || rt == "Int") {
                    return "Double"
                }
            }
            if n.text == "&" || n.text == "|" || n.text == "^" {
                if lt == rt && (lt == "Int" || lt == "Long" || lt == "Int32" || lt == "Int64") {
                    return lt
                }
                self.fail("SEM-003", "operator " + n.text + " needs matching Int/Long, got " + lt + "/" + rt, n)
                return "Error"
            }
            if n.text == "<<" || n.text == ">>" {
                Bool wideLeft = lt == "Long" || lt == "Int64" || lt == "Int32"
                Bool narrowLeft = lt == "Int"
                Bool shiftCount = rt == "Int" || rt == "Int32" || rt == "Int64" || rt == "Long"
                if (wideLeft || narrowLeft) && shiftCount {
                    if wideLeft { return lt }
                    return "Int"
                }
                self.fail("SEM-003", "operator " + n.text + " needs Int/Long left and Int right, got " + lt + "/" + rt, n)
                return "Error"
            }
            if (lt == "Int128" || rt == "Int128") {
                return "Int128"
            }
            if (lt == "Int64" || lt == "Int32" || lt == "Long") && (rt == "Int" || rt == "Int32" || rt == "Int64" || rt == "Long") {
                return lt
            }
            if (rt == "Int64" || rt == "Int32" || rt == "Long") && (lt == "Int" || lt == "Int32" || lt == "Int64" || lt == "Long") {
                return rt
            }
            if lt != "Int" || rt != "Int" {
                self.fail("SEM-003", "operator " + n.text + " needs Int, got " + lt + "/" + rt, n)
                return "Error"
            }
            return "Int"
        }
        if n.kind == "MethodCall" {
            return self.checkMethodCall(n)
        }
        if n.kind == "Call" {
            return self.checkCall(n)
        }
        if n.kind == "Member" {
            if n.kids.length() == 0 {
                return "Any"
            }
            String bt = self.typeOf(n.kids.get(0))
            if bt == "Error" {
                return "Error"
            }
            Int fi = self.findField(bt, n.text)
            if fi >= 0 {
                return self.fieldTypes.get(fi)
            }
            Int ei = 0
            while ei < self.enumNames.length() {
                if self.enumNames.get(ei) == bt {
                    return bt
                }
                ei = ei + 1
            }
            return "Any"
        }
        self.fail("SEM-001", "unsupported expression: " + n.kind, n)
        return "Error"
    }

    String syntacticType(AstNode n) {
        if n.kind == "Int" { return "Int" }
        if n.kind == "Long" { return "Long" }
        if n.kind == "Double" { return "Double" }
        if n.kind == "Bool" { return "Bool" }
        if n.kind == "Char" { return "Char" }
        if n.kind == "String" { return "String" }
        if n.kind == "Cast" { return n.text }
        if n.kind == "Unary" && n.kids.length() > 0 { return self.syntacticType(n.kids.get(0)) }
        if n.kind == "Binary" && n.kids.length() > 1 {
            if n.text == "==" || n.text == "!=" || n.text == "<" || n.text == "<=" ||
               n.text == ">" || n.text == ">=" || n.text == "&&" || n.text == "||" {
                return "Bool"
            }
            if self.syntacticType(n.kids.get(0)) == "Double" || self.syntacticType(n.kids.get(1)) == "Double" ||
               self.syntacticType(n.kids.get(0)) == "Float" || self.syntacticType(n.kids.get(1)) == "Float" {
                return "Double"
            }
            return "Int"
        }
        if n.kind == "Call" && n.text == "Ok" && n.kids.length() > 0 {
            return self.syntacticType(n.kids.get(0))
        }
        return "Int"
    }

    String spawnReturnType(AstNode n) {
        if n.kind == "Return" && n.kids.length() > 0 {
            AstNode v = n.kids.get(0)
            if v.kind == "Call" && v.text == "Ok" && v.kids.length() > 0 {
                return self.syntacticType(v.kids.get(0))
            }
        }
        Int i = 0
        while i < n.kids.length() {
            String r = self.spawnReturnType(n.kids.get(i))
            if r != "" {
                return r
            }
            i = i + 1
        }
        return ""
    }

    String spawnLambdaType(AstNode lam) {
        String vt = self.spawnReturnType(lam)
        if vt == "" {
            vt = "Int"
        }
        return "Result<" + vt + ",TaskError>()"
    }

    String checkMethodCall(AstNode n) {
        if n.kids.length() < 1 {
            return "Error"
        }
        String bt = self.typeOf(n.kids.get(0))
        if bt == "Any" || bt == "Error" {
            return bt
        }
        String mth = n.text
        Int argc = n.kids.length() - 1
        if bt == "AtomicInt" {
            if mth == "load" { return "Int" }
            if mth == "store" {
                if argc != 1 { self.fail("SEM-004", "AtomicInt.store expects 1 argument", n) }
                return "Unit"
            }
            if mth == "cas" || mth == "compareExchange" { return "Bool" }
            self.fail("SEM-001", "undefined method: AtomicInt." + mth, n)
            return "Error"
        }
        if bt == "AtomicBool" {
            if mth == "load" { return "Bool" }
            if mth == "store" {
                if argc != 1 { self.fail("SEM-004", "AtomicBool.store expects 1 argument", n) }
                return "Unit"
            }
            if mth == "cas" || mth == "compareExchange" { return "Bool" }
            self.fail("SEM-001", "undefined method: AtomicBool." + mth, n)
            return "Error"
        }
        if bt.indexOf("AtomicRef<") == 0 {
            if mth == "load" { return bt.substring(10, bt.length() - 11) }
            if mth == "store" {
                if argc != 1 { self.fail("SEM-004", "AtomicRef.store expects 1 argument", n) }
                return "Unit"
            }
            if mth == "cas" || mth == "compareExchange" { return "Bool" }
            self.fail("SEM-001", "undefined method: AtomicRef." + mth, n)
            return "Error"
        }
        if bt.indexOf("Channel<") == 0 {
            String elementType = bt.substring(8, bt.length() - 9)
            if mth == "send" { return "Result<void,CancelledError>" }
            if mth == "receive" { return "Result<" + elementType + ",CancelledError>" }
            if mth == "close" { return "Unit" }
            self.fail("SEM-001", "undefined method: Channel." + mth, n)
            return "Error"
        }
        if self.isMutexType(bt) {
            if mth == "withLock" {
                if argc != 1 {
                    self.fail("SEM-004", "Mutex.withLock expects 1 argument", n)
                    return "Error"
                }
                String elem = self.mutexElement(bt)
                self.argType(n.kids.get(1), "Unit(" + elem + ")")
                return "Result<void,TaskError>"
            }
            self.fail("SEM-001", "undefined method: Mutex." + mth, n)
            return "Error"
        }
        if bt == "Context" {
            if mth == "isCancelled" {
                if argc != 0 { self.fail("SEM-004", "Context.isCancelled expects 0 arguments", n) }
                return "Bool"
            }
            if mth == "cancel" {
                if argc != 0 { self.fail("SEM-004", "Context.cancel expects 0 arguments", n) }
                return "Unit"
            }
            if mth == "wait" {
                if argc != 0 { self.fail("SEM-004", "Context.wait expects 0 arguments", n) }
                return "Unit"
            }
            self.fail("SEM-001", "undefined method: Context." + mth, n)
            return "Error"
        }
        if bt == "TaskGroup" {
            if mth == "spawn" {
                if argc != 1 { self.fail("SEM-004", "TaskGroup.spawn expects 1 argument", n) }
                String exp = "Result<Int,TaskError>()"
                if argc == 1 { exp = self.spawnLambdaType(n.kids.get(1)) }
                self.argType(n.kids.get(1), exp)
                return "Task<" + self.resultValueType(self.fnRetType(exp)) + ">"
            }
            if mth == "cancel" {
                if argc != 0 { self.fail("SEM-004", "TaskGroup.cancel expects 0 arguments", n) }
                return "Unit"
            }
            if mth == "close" {
                if argc != 0 { self.fail("SEM-004", "TaskGroup.close expects 0 arguments", n) }
                return "Result<void,TaskError>"
            }
            self.fail("SEM-001", "undefined method: TaskGroup." + mth, n)
            return "Error"
        }
        if self.isTaskType(bt) {
            if mth == "join" || mth == "joinDeadline" {
                if mth == "joinDeadline" && argc != 1 {
                    self.fail("SEM-004", "Task.joinDeadline expects 1 argument", n)
                }
                if mth == "join" && argc != 0 {
                    self.fail("SEM-004", "Task.join expects 0 arguments", n)
                }
                return "Result<" + self.taskElement(bt) + ",TaskError>"
            }
            self.fail("SEM-001", "undefined method: Task." + mth, n)
            return "Error"
        }
        if bt == "Bytes" {
            if mth == "length" || mth == "get" {
                return "Int"
            }
            if mth == "slice" {
                return "Bytes"
            }
            if mth == "toString" {
                return "String"
            }
            if mth == "set" || mth == "append" || mth == "push" {
                return "Unit"
            }
        }
        if bt == "Bytes" {
            if mth == "length" || mth == "get" {
                return "Int"
            }
            if mth == "slice" {
                return "Bytes"
            }
            if mth == "toString" {
                return "String"
            }
            if mth == "set" || mth == "append" || mth == "push" {
                return "Unit"
            }
        }
        if bt == "String" {
            if mth == "length" || mth == "indexOf" || mth == "indexOfByte" || mth == "get" {
                return "Int"
            }
            if mth == "substring" || mth == "charAt" {
                return "String"
            }
            if mth == "trim" || mth == "replace" || mth == "toUpper" || mth == "toLower" {
                return "String"
            }
            if mth == "startsWith" || mth == "endsWith" {
                return "Bool"
            }
            if mth == "split" {
                return "List<String>"
            }
        }
        if self.isSetType(bt) {
            if mth == "length" {
                return "Int"
            }
            if mth == "has" {
                return "Bool"
            }
            if mth == "add" || mth == "remove" {
                return "Bool"
            }
            if mth == "clear" {
                return "Unit"
            }
        }
        if self.isResultType(bt) {
            if mth == "isOk" || mth == "isErr" {
                return "Bool"
            }
            if mth == "value" || mth == "unwrapOr" {
                return self.resultValueType(bt)
            }
            if mth == "error" {
                return self.resultErrorType(bt)
            }
        }
        if self.elementType(bt) != "Any" {
            if mth == "length" {
                return "Int"
            }
            if mth == "copy" {
                return "List<" + self.elementType(bt) + ">"
            }
            if mth == "get" {
                return self.elementType(bt)
            }
            if mth == "push" || mth == "remove" || mth == "set" || mth == "insert" || mth == "clear" {
                return "Unit"
            }
            if mth == "tryGet" || mth == "tryRemove" {
                return "Result<" + self.elementType(bt) + ",Error>"
            }
            if mth == "trySet" || mth == "tryInsert" {
                return "Result<Unit,Error>"
            }
            if mth == "join" {
                return "String"
            }
        }
        if self.isMapType(bt) {
            if mth == "length" {
                return "Int"
            }
            if mth == "has" {
                return "Bool"
            }
            if mth == "put" || mth == "remove" {
                return "Bool"
            }
            if mth == "clear" {
                return "Unit"
            }
            if mth == "getOr" || mth == "removeOr" {
                return self.mapValueType(bt)
            }
            if mth == "tryGet" {
                return "Result<" + self.mapValueType(bt) + ",Error>"
            }
            if mth == "keys" {
                return "List<" + self.mapKeyType(bt) + ">"
            }
            if mth == "values" {
                return "List<" + self.mapValueType(bt) + ">"
            }
            if mth == "entries" {
                if bt == "Map<String,Int>" {
                    return "List<Pair>"
                }
                if bt == "Map<Int,Int>" {
                    return "List<IntPair>"
                }
                return "List<" + self.entryClassName(self.mapKeyType(bt), self.mapValueType(bt)) + ">"
            }
        }
        if self.isProtocolName(bt) {
            String pr = self.protocolRet(bt, mth)
            if pr != "Any" {
                String pps = self.protocolParams(bt, mth)
                List<String> pwant = []
                if pps != "" {
                    pwant = splitTop(pps)
                }
                if pwant.length() != argc {
                    self.fail("SEM-004", mth + " expects " + str(pwant.length()) + " arguments, got " + str(argc), n)
                    return "Error"
                }
                Int pai = 0
                while pai < argc && !self.tooManyErrors() {
                    String pat = self.argType(n.kids.get(pai + 1), pwant.get(pai))
                    if pat != "Error" && !self.isAssignable(pwant.get(pai), pat) {
                        self.fail("SEM-003", "argument " + str(pai + 1) + " of " + mth + ": expected " + pwant.get(pai) + ", got " + pat, n)
                    }
                    pai = pai + 1
                }
                return pr
            }
        }
        Int mi = self.findMethod(bt, mth)
        if mi < 0 {
            self.fail("SEM-001", "undefined method: " + bt + "." + mth, n)
            return "Error"
        }
        String ps = self.methodParams.get(mi)
        if ps == "" {
            if argc != 0 {
                self.fail("SEM-004", mth + " expects 0 arguments, got " + str(argc), n)
                return "Error"
            }
            return self.methodRets.get(mi)
        }
        List<String> want = splitTop(ps)
        if want.length() != argc {
            self.fail("SEM-004", mth + " expects " + str(want.length()) + " arguments, got " + str(argc), n)
            return "Error"
        }
        Int ai = 0
        while ai < argc && !self.tooManyErrors() {
            String at = self.argType(n.kids.get(ai + 1), want.get(ai))
            if at != "Error" && !self.isAssignable(want.get(ai), at) {
                self.fail("SEM-003", "argument " + str(ai + 1) + " of " + mth + ": expected " + want.get(ai) + ", got " + at, n)
            }
            ai = ai + 1
        }
        return self.methodRets.get(mi)
    }

    String argType(AstNode arg, String want) {
        if arg.kind == "Lambda" {
            String oldExp = self.expectedLambda
            self.expectedLambda = want
            String t = self.typeOf(arg)
            self.expectedLambda = oldExp
            return t
        }
        return self.typeOf(arg)
    }

    String checkCall(AstNode n) {
        Int argc = n.kids.length()
        if n.text == "AtomicInt" || n.text == "AtomicBool" {
            if argc > 1 {
                self.fail("SEM-004", n.text + " expects 0 or 1 argument", n)
                return "Error"
            }
            if argc == 1 {
                String at = self.typeOf(n.kids.get(0))
                String want = "Int"
                if n.text == "AtomicBool" { want = "Bool" }
                if at != "Error" && !self.sameType(at, want) {
                    self.fail("SEM-003", n.text + " expects " + want + ", got " + at, n)
                    return "Error"
                }
            }
            return n.text
        }
        if n.text == "AtomicRef" {
            if argc > 1 {
                self.fail("SEM-004", "AtomicRef expects 0 or 1 argument", n)
                return "Error"
            }
            String inner = "String"
            if argc == 1 {
                inner = self.typeOf(n.kids.get(0))
                if inner == "Error" { return "Error" }
            }
            return "AtomicRef<" + inner + ">"
        }
        if n.text == "Channel" || n.text.startsWith("Channel<") {
            if argc != 1 {
                self.fail("SEM-004", "Channel expects 1 argument", n)
                return "Error"
            }
            self.typeOf(n.kids.get(0))
            if n.text.startsWith("Channel<") { return n.text }
            return "Channel<Int>"
        }
        if n.text == "Mutex" {
            if argc != 1 {
                self.fail("SEM-004", "Mutex expects 1 argument", n)
                return "Error"
            }
            String it = self.typeOf(n.kids.get(0))
            if it == "Error" { return "Error" }
            return "Mutex<" + it + ">"
        }
        if n.text == "Context.background" {
            if argc != 0 {
                self.fail("SEM-004", "Context.background expects 0 arguments", n)
            }
            return "Context"
        }
        if n.text == "Context.withCancel" {
            if argc != 1 {
                self.fail("SEM-004", "Context.withCancel expects 1 argument", n)
                return "Context"
            }
            String pt = self.typeOf(n.kids.get(0))
            if pt != "Error" && pt != "Context" {
                self.fail("SEM-003", "Context.withCancel expects Context, got " + pt, n)
            }
            return "Context"
        }
        if n.text == "Context.withDeadline" || n.text == "Context.withTimeout" {
            if argc != 2 {
                self.fail("SEM-004", n.text + " expects 2 arguments", n)
                return "Context"
            }
            String pt = self.typeOf(n.kids.get(0))
            if pt != "Error" && pt != "Context" {
                self.fail("SEM-003", n.text + " expects Context, got " + pt, n)
            }
            self.typeOf(n.kids.get(1))
            return "Context"
        }
        if n.text == "TaskGroup.create" {
            if argc != 1 {
                self.fail("SEM-004", "TaskGroup.create expects 1 argument", n)
                return "Error"
            }
            String ct = self.typeOf(n.kids.get(0))
            if ct != "Error" && ct != "Context" {
                self.fail("SEM-003", "TaskGroup.create expects Context, got " + ct, n)
            }
            return "TaskGroup"
        }
        if n.text == "diagnoseRaw" {
            if argc != 1 {
                self.fail("SEM-004", "diagnoseRaw expects 1 argument", n)
            } else {
                self.typeOf(n.kids.get(0))
            }
            return "Int"
        }
        if n.text == "exitRaw" {
            if argc != 1 {
                self.fail("SEM-004", "exitRaw expects 1 argument", n)
            } else {
                self.typeOf(n.kids.get(0))
            }
            return "Int"
        }
        if n.text == "listFiles" {
            if argc != 1 {
                self.fail("SEM-004", "listFiles expects 1 argument", n)
            } else {
                self.typeOf(n.kids.get(0))
            }
            return "String"
        }
        if n.text == "readFile" {
            if argc != 1 {
                self.fail("SEM-004", "readFile expects 1 argument", n)
            } else {
                self.typeOf(n.kids.get(0))
            }
            return "String"
        }
        if n.text == "nowMonoRaw" || n.text == "nowWallRaw" {
            if argc != 0 {
                self.fail("SEM-004", n.text + " expects 0 arguments", n)
            }
            return "Long"
        }
        if n.text == "resourceExistsRaw" {
            if argc != 1 { self.fail("SEM-004", "resourceExistsRaw expects 1 argument", n) } else { self.typeOf(n.kids.get(0)) }
            return "Int"
        }
        if n.text == "readResourceTextRaw" {
            if argc != 1 { self.fail("SEM-004", "readResourceTextRaw expects 1 argument", n) } else { self.typeOf(n.kids.get(0)) }
            return "String"
        }
        if n.text == "resourceCountRaw" {
            return "Int"
        }
        if n.text == "readFileTextRaw" {
            if argc != 1 {
                self.fail("SEM-004", "readFileTextRaw expects 1 argument", n)
            } else {
                self.typeOf(n.kids.get(0))
            }
            return "String"
        }
        if n.text == "readFileTextError" {
            return "Int"
        }
        if n.text == "fileExistsRaw" {
            if argc != 1 {
                self.fail("SEM-004", "fileExistsRaw expects 1 argument", n)
            } else {
                self.typeOf(n.kids.get(0))
            }
            return "Int"
        }
        if n.text == "platformRaw" {
            if argc != 0 {
                self.fail("SEM-004", "platformRaw expects 0 arguments", n)
            }
            return "String"
        }
        if n.text == "Set.of" {
            String elementType = "Int"
            Bool seenElement = false
            Int i = 0
            while i < argc {
                AstNode arg = n.kids.get(i)
                String at = self.typeOf(arg)
                if arg.kind == "Int" && !self.intFits32(arg.text) {
                    at = "Long"
                }
                if arg.kind == "Unary" && arg.kids.length() > 0 && arg.kids.get(0).kind == "Int" && !self.intFits32(arg.kids.get(0).text) {
                    at = "Long"
                }
                if at == "Error" || at == "Unit" || at == "Void" || !self.knownType(at) {
                    self.fail("SEM-003", "Set.of unsupported element type: " + at, n)
                } else if !seenElement {
                    elementType = at
                    seenElement = true
                } else if at == elementType {
                    // same type
                } else if elementType == "Int" && at == "Long" {
                    elementType = "Long"
                } else if elementType == "Long" && at == "Int" {
                    // keep Long
                } else {
                    self.fail("SEM-003", "Set.of mixed element types", n)
                }
                i = i + 1
            }
            return "Set<" + elementType + ">"
        }
        if n.text == "Ok" || n.text == "Err" {
            if !self.isResultType(self.curRet) {
                self.fail("SEM-003", n.text + " requires Result return type", n)
                return "Error"
            }
            if argc > 1 {
                self.fail("SEM-004", n.text + " expects 0 or 1 argument, got " + str(argc), n)
                return "Error"
            }
            if argc > 0 {
                self.typeOf(n.kids.get(0))
            }
            return self.curRet
        }
        if n.text == "super.deinit" {
            return "Unit"
        }
        Int dot = lastDot(n.text)
        if dot >= 0 {
            String base = n.text.substring(0, dot)
            String mth = n.text.substring(dot + 1, n.text.length() - dot - 1)
            String bt = self.pathType(base)
            if bt == "Any" {
                self.fail("SEM-001", "undefined symbol: " + base, n)
                return "Error"
            }
            if bt == "AtomicInt" {
                if mth == "load" { return "Int" }
                if mth == "store" {
                    if argc != 1 { self.fail("SEM-004", "AtomicInt.store expects 1 argument", n) }
                    return "Unit"
                }
                if mth == "cas" || mth == "compareExchange" { return "Bool" }
                self.fail("SEM-001", "undefined method: AtomicInt." + mth, n)
                return "Error"
            }
            if bt == "AtomicBool" {
                if mth == "load" { return "Bool" }
                if mth == "store" {
                    if argc != 1 { self.fail("SEM-004", "AtomicBool.store expects 1 argument", n) }
                    return "Unit"
                }
                if mth == "cas" || mth == "compareExchange" { return "Bool" }
                self.fail("SEM-001", "undefined method: AtomicBool." + mth, n)
                return "Error"
            }
            if bt.indexOf("AtomicRef<") == 0 {
                if mth == "load" { return bt.substring(10, bt.length() - 11) }
                if mth == "store" {
                    if argc != 1 { self.fail("SEM-004", "AtomicRef.store expects 1 argument", n) }
                    return "Unit"
                }
                if mth == "cas" || mth == "compareExchange" { return "Bool" }
                self.fail("SEM-001", "undefined method: AtomicRef." + mth, n)
                return "Error"
            }
            if bt.indexOf("Channel<") == 0 {
                String elementType = bt.substring(8, bt.length() - 9)
                if mth == "send" { return "Result<void,CancelledError>" }
                if mth == "receive" { return "Result<" + elementType + ",CancelledError>" }
                if mth == "close" { return "Unit" }
                self.fail("SEM-001", "undefined method: Channel." + mth, n)
                return "Error"
            }
            if self.isMutexType(bt) {
                if mth == "withLock" {
                    if argc != 1 {
                        self.fail("SEM-004", "Mutex.withLock expects 1 argument", n)
                        return "Error"
                    }
                    self.argType(n.kids.get(0), "Unit(" + self.mutexElement(bt) + ")")
                    return "Result<void,TaskError>"
                }
                self.fail("SEM-001", "undefined method: Mutex." + mth, n)
                return "Error"
            }
            if bt == "Context" {
                if mth == "isCancelled" {
                    if argc != 0 { self.fail("SEM-004", "Context.isCancelled expects 0 arguments", n) }
                    return "Bool"
                }
                if mth == "cancel" {
                    if argc != 0 { self.fail("SEM-004", "Context.cancel expects 0 arguments", n) }
                    return "Unit"
                }
                if mth == "wait" {
                    if argc != 0 { self.fail("SEM-004", "Context.wait expects 0 arguments", n) }
                    return "Unit"
                }
                self.fail("SEM-001", "undefined method: Context." + mth, n)
                return "Error"
            }
            if bt == "TaskGroup" {
                if mth == "spawn" {
                    if argc != 1 { self.fail("SEM-004", "TaskGroup.spawn expects 1 argument", n) }
                    String exp = "Result<Int,TaskError>()"
                    if argc == 1 { exp = self.spawnLambdaType(n.kids.get(0)) }
                    self.argType(n.kids.get(0), exp)
                    return "Task<" + self.resultValueType(self.fnRetType(exp)) + ">"
                }
                if mth == "cancel" {
                    if argc != 0 { self.fail("SEM-004", "TaskGroup.cancel expects 0 arguments", n) }
                    return "Unit"
                }
                if mth == "close" {
                    if argc != 0 { self.fail("SEM-004", "TaskGroup.close expects 0 arguments", n) }
                    return "Result<void,TaskError>"
                }
                self.fail("SEM-001", "undefined method: TaskGroup." + mth, n)
                return "Error"
            }
            if self.isTaskType(bt) {
                if mth == "join" || mth == "joinDeadline" {
                    if mth == "joinDeadline" && argc != 1 {
                        self.fail("SEM-004", "Task.joinDeadline expects 1 argument", n)
                    }
                    if mth == "join" && argc != 0 {
                        self.fail("SEM-004", "Task.join expects 0 arguments", n)
                    }
                    return "Result<" + self.taskElement(bt) + ",TaskError>"
                }
                self.fail("SEM-001", "undefined method: Task." + mth, n)
                return "Error"
            }
            if bt == "Bytes" {
                if mth == "fromString" {
                    return "Bytes"
                }
                if mth == "alloc" {
                    if argc != 1 { self.fail("SEM-004", "Bytes.alloc expects 1 argument", n) }
                    return "Bytes"
                }
                if mth == "empty" {
                    if argc != 0 { self.fail("SEM-004", "Bytes.empty expects 0 arguments", n) }
                    return "Bytes"
                }
                if mth == "length" || mth == "get" {
                    return "Int"
                }
                if mth == "slice" {
                    return "Bytes"
                }
                if mth == "toString" {
                    return "String"
                }
                if mth == "set" || mth == "append" || mth == "push" {
                    return "Unit"
                }
            }
            if bt == "String" {
                if mth == "length" || mth == "get" {
                    return "Int"
                }
                if mth == "indexOf" || mth == "indexOfByte" {
                    return "Int"
                }
                if mth == "substring" || mth == "charAt" {
                    return "String"
                }
                if mth == "trim" || mth == "replace" || mth == "toUpper" || mth == "toLower" {
                    return "String"
                }
                if mth == "startsWith" || mth == "endsWith" {
                    return "Bool"
                }
                if mth == "split" {
                    return "List<String>"
                }
            }
            if self.isSetType(bt) {
                if mth == "length" {
                    return "Int"
                }
                if mth == "has" {
                    return "Bool"
                }
                if mth == "add" || mth == "remove" {
                    return "Bool"
                }
                if mth == "clear" {
                    return "Unit"
                }
            }
            if self.isResultType(bt) {
                if mth == "isOk" || mth == "isErr" {
                    return "Bool"
                }
                if mth == "unwrapOr" {
                    return self.resultValueType(bt)
                }
                if mth == "value" {
                    return self.resultValueType(bt)
                }
                if mth == "error" {
                    return self.resultErrorType(bt)
                }
            }
            if self.elementType(bt) != "Any" {
                if mth == "length" {
                    return "Int"
                }
                if mth == "copy" {
                    return "List<" + self.elementType(bt) + ">"
                }
                if mth == "get" {
                    return self.elementType(bt)
                }
                if mth == "push" || mth == "set" || mth == "insert" || mth == "remove" || mth == "clear" {
                    return "Unit"
                }
                if mth == "tryGet" || mth == "tryRemove" {
                    return "Result<" + self.elementType(bt) + ",Error>"
                }
                if mth == "trySet" || mth == "tryInsert" {
                    return "Result<Unit,Error>"
                }
                if mth == "join" {
                    return "String"
                }
            }
            if self.isMapType(bt) {
                if mth == "length" {
                    return "Int"
                }
                if mth == "has" {
                    return "Bool"
                }
                if mth == "getOr" {
                    return self.mapValueType(bt)
                }
                if mth == "put" || mth == "remove" {
                    return "Bool"
                }
                if mth == "clear" {
                    return "Unit"
                }
                if mth == "getOr" || mth == "removeOr" {
                    return self.mapValueType(bt)
                }
                if mth == "tryGet" {
                    return "Result<" + self.mapValueType(bt) + ",Error>"
                }
                if mth == "keys" {
                    return "List<" + self.mapKeyType(bt) + ">"
                }
                if mth == "values" {
                    return "List<" + self.mapValueType(bt) + ">"
                }
                if mth == "entries" {
                    if bt == "Map<String,Int>" {
                        return "List<Pair>"
                    }
                    if bt == "Map<Int,Int>" {
                        return "List<IntPair>"
                    }
                    return "List<" + self.entryClassName(self.mapKeyType(bt), self.mapValueType(bt)) + ">"
                }
            }
            if self.isProtocolName(bt) {
                String pr = self.protocolRet(bt, mth)
                if pr != "Any" {
                    String pps = self.protocolParams(bt, mth)
                    List<String> pwant = []
                    if pps != "" {
                        pwant = splitTop(pps)
                    }
                    if pwant.length() != argc {
                        self.fail("SEM-004", mth + " expects " + str(pwant.length()) + " arguments, got " + str(argc), n)
                        return "Error"
                    }
                    Int pai = 0
                    while pai < argc && !self.tooManyErrors() {
                        String pat = self.argType(n.kids.get(pai), pwant.get(pai))
                        if pat != "Error" && !self.isAssignable(pwant.get(pai), pat) {
                            self.fail("SEM-003", "argument " + str(pai + 1) + " of " + mth + ": expected " + pwant.get(pai) + ", got " + pat, n)
                        }
                        pai = pai + 1
                    }
                    return pr
                }
            }
            String fty = self.fieldType(bt, mth)
            if self.isFunctionType(fty) {
                List<String> want = self.fnParams(fty)
                if want.length() != argc {
                    self.fail("SEM-004", mth + " expects " + str(want.length()) + " arguments, got " + str(argc), n)
                    return "Error"
                }
                Int ai = 0
                while ai < argc && !self.tooManyErrors() {
                    String at = self.argType(n.kids.get(ai), want.get(ai))
                    if at != "Error" && !self.isAssignable(want.get(ai), at) {
                        self.fail("SEM-003", "argument " + str(ai + 1) + " of " + mth + ": expected " + want.get(ai) + ", got " + at, n)
                    }
                    ai = ai + 1
                }
                return self.fnRetType(fty)
            }
            Int mi = self.findMethod(bt, mth)
            if mi < 0 {
                self.fail("SEM-001", "undefined method: " + bt + "." + mth, n)
                return "Error"
            }
            String ps = self.methodParams.get(mi)
            if ps == "" {
                if argc != 0 {
                    self.fail("SEM-004", mth + " expects 0 arguments, got " + str(argc), n)
                    return "Error"
                }
                return self.methodRets.get(mi)
            }
            List<String> want = splitTop(ps)
            if want.length() != argc {
                self.fail("SEM-004", mth + " expects " + str(want.length()) + " arguments, got " + str(argc), n)
                return "Error"
            }
            Int ai = 0
            while ai < argc && !self.tooManyErrors() {
                String at = self.argType(n.kids.get(ai), want.get(ai))
                if at != "Error" && !self.isAssignable(want.get(ai), at) {
                    self.fail("SEM-003", "argument " + str(ai + 1) + " of " + mth + ": expected " + want.get(ai) + ", got " + at, n)
                }
                ai = ai + 1
            }
            return self.methodRets.get(mi)
        }
        Int ffi = ffiIndex(n.text)
        if ffi >= 0 {
            return ffiRet(n.text)
        }
        if n.text == "print" {
            if argc != 1 {
                self.fail("SEM-004", "print expects 1 argument, got " + str(argc), n)
            } else {
                self.typeOf(n.kids.get(0))
            }
            return "Unit"
        }
        if n.text == "str" {
            if argc != 1 {
                self.fail("SEM-004", "str expects 1 argument, got " + str(argc), n)
            } else {
                self.typeOf(n.kids.get(0))
            }
            return "String"
        }
        if n.text == "xdkAnnotationRegistry" {
            if argc != 0 {
                self.fail("SEM-004", "xdkAnnotationRegistry expects 0 arguments", n)
                return "Error"
            }
            if self.findClass("AnnotationRegistry") < 0 {
                self.fail("SEM-001", "xdkAnnotationRegistry requires import xdk.annotations", n)
                return "Error"
            }
            return "AnnotationRegistry"
        }
        if n.text == "xdkAnnotationRegistryVersion" {
            if argc != 0 {
                self.fail("SEM-004", "xdkAnnotationRegistryVersion expects 0 arguments", n)
                return "Error"
            }
            if self.findClass("AnnotationRegistry") < 0 {
                self.fail("SEM-001", "xdkAnnotationRegistryVersion requires import xdk.annotations", n)
                return "Error"
            }
            return "Int"
        }
        Int fvi = self.findVar(n.text)
        if fvi >= 0 && self.isFunctionType(self.varTypes.get(fvi)) {
            String ft = self.varTypes.get(fvi)
            List<String> want = self.fnParams(ft)
            if want.length() != argc {
                self.fail("SEM-004", n.text + " expects " + str(want.length()) + " arguments, got " + str(argc), n)
                return "Error"
            }
            Int ai = 0
            while ai < argc && !self.tooManyErrors() {
                String at = self.argType(n.kids.get(ai), want.get(ai))
                if at != "Error" && !self.isAssignable(want.get(ai), at) {
                    self.fail("SEM-003", "argument " + str(ai + 1) + " of " + n.text + ": expected " + want.get(ai) + ", got " + at, n)
                }
                ai = ai + 1
            }
            return self.fnRetType(ft)
        }
        Int idx = self.findFn(n.text)
        if idx < 0 {
            self.fail("SEM-001", "undefined function: " + n.text, n)
            return "Error"
        }
        String ps = self.fnParams.get(idx)
        if ps == "" {
            if argc != 0 {
                self.fail("SEM-004", n.text + " expects 0 arguments, got " + str(argc), n)
                return "Error"
            }
            return self.fnRets.get(idx)
        }
        List<String> want = splitTop(ps)
        if want.length() != argc {
            self.fail("SEM-004", n.text + " expects " + str(want.length()) + " arguments, got " + str(argc), n)
            return "Error"
        }
        Int i = 0
        while i < argc && !self.tooManyErrors() {
            String at = self.argType(n.kids.get(i), want.get(i))
            if at != "Error" && !self.isAssignable(want.get(i), at) {
                self.fail("SEM-003", "argument " + str(i + 1) + " of " + n.text + ": expected " + want.get(i) + ", got " + at, n)
            }
            i = i + 1
        }
        return self.fnRets.get(idx)
    }
}


// 编译器生成的 Runtime 注解元数据条目；只用于 B2.3 C 代码发射。
class AnnotationUseMeta {
    final AstNode use
    final AstNode decl
    final String typeName
    final String target
    final String targetName
    final Int repeatIndex

    AnnotationUseMeta(AstNode use, AstNode decl, String typeName,
                      String target, String targetName, Int repeatIndex) {
        self.use = use
        self.decl = decl
        self.typeName = typeName
        self.target = target
        self.targetName = targetName
        self.repeatIndex = repeatIndex
    }
}

class CGen {
    final AstNode program
    final List<String> lines
    final List<String> vars
    final List<String> varTypes
    Int tmp
    String err
    String curClass
    String curRet
    String curCtxExpr
    final List<AstNode> defers
    final List<String> deferErrs
    final List<String> breakTargets
    final List<AstNode> lambdas
    final List<String> lambdaTypes
    final List<String> lambdaCaptures
    final List<String> lambdaCaptureTypes
    final List<String> lambdaCaptureScanned
    final List<String> lambdaOwners
    final List<String> lambdaModes
    final List<String> ffiCallNames
    final List<String> ffiCallCNames
    final List<String> ffiCallRets
    final List<String> ffiCallSpecs
    final List<String> ffiCallErrParams
    final List<String> ffiCallErrRets
    final List<String> genericMaps
    final List<String> genericSets
    String lambdaSelfType

    CGen(AstNode program, List<String> callNames, List<String> callCNames, List<String> callRets, List<String> callSpecs, List<String> callErrParams, List<String> callErrRets) {
        self.program = program
        self.lines = []
        self.vars = []
        self.varTypes = []
        self.tmp = 0
        self.err = ""
        self.curClass = ""
        self.curRet = "Int"
        self.curCtxExpr = "NULL"
        self.defers = []
        self.deferErrs = []
        self.breakTargets = []
        self.lambdas = []
        self.lambdaTypes = []
        self.lambdaCaptures = []
        self.lambdaCaptureTypes = []
        self.lambdaCaptureScanned = []
        self.lambdaOwners = []
        self.lambdaModes = []
        self.ffiCallNames = callNames
        self.ffiCallCNames = callCNames
        self.ffiCallRets = callRets
        self.ffiCallSpecs = callSpecs
        self.ffiCallErrParams = callErrParams
        self.ffiCallErrRets = callErrRets
        self.genericMaps = []
        self.genericSets = []
        self.lambdaSelfType = ""
    }

    Bool hasError() {
        return self.err != ""
    }

    Void fail(String msg) {
        if self.err == "" {
            self.err = msg
        }
    }

    Void emit(String line) {
        self.lines.push(line)
    }

    String temp() {
        self.tmp = self.tmp + 1
        return "xn_t" + str(self.tmp)
    }

    AstNode retNode(AstNode fn) {
        Int i = 0
        while i < fn.kids.length() {
            AstNode k = fn.kids.get(i)
            if k.kind == "Ret" {
                return k
            }
            i = i + 1
        }
        return new AstNode("Ret", "Unit", fn.line, fn.col)
    }

    List<AstNode> paramsOf(AstNode fn) {
        List<AstNode> ps = []
        Int i = 0
        while i < fn.kids.length() {
            AstNode k = fn.kids.get(i)
            if k.kind == "Param" {
                ps.push(k)
            }
            i = i + 1
        }
        return ps
    }

    Bool isProtocol(String name) {
        Int i = 0
        while i < self.program.kids.length() {
            AstNode n = self.program.kids.get(i)
            if n.kind == "Protocol" && n.text == name {
                return true
            }
            i = i + 1
        }
        return false
    }

    String protoRet(String pname, String mname) {
        Int i = 0
        while i < self.program.kids.length() {
            AstNode p = self.program.kids.get(i)
            if p.kind == "Protocol" && p.text == pname {
                Int j = 0
                while j < p.kids.length() {
                    AstNode sig = p.kids.get(j)
                    if sig.kind == "Sig" && sig.text == mname {
                        Int k = 0
                        while k < sig.kids.length() {
                            if sig.kids.get(k).kind == "Ret" {
                                return sig.kids.get(k).text
                            }
                            k = k + 1
                        }
                    }
                    j = j + 1
                }
            }
            i = i + 1
        }
        return "Unit"
    }

    List<AstNode> protoParams(String pname, String mname) {
        List<AstNode> res = []
        Int i = 0
        while i < self.program.kids.length() {
            AstNode p = self.program.kids.get(i)
            if p.kind == "Protocol" && p.text == pname {
                Int j = 0
                while j < p.kids.length() {
                    AstNode sig = p.kids.get(j)
                    if sig.kind == "Sig" && sig.text == mname {
                        Int k = 0
                        while k < sig.kids.length() {
                            if sig.kids.get(k).kind == "Param" {
                                res.push(sig.kids.get(k))
                            }
                            k = k + 1
                        }
                    }
                    j = j + 1
                }
            }
            i = i + 1
        }
        return res
    }

    String ctype(String ty) {
        if ty.length() > 1 && ty.substring(ty.length() - 1, 1) == "?" {
            return self.ctype(ty.substring(0, ty.length() - 1))
        }
        if ty == "Int" {
            return "int64_t"
        }
        if ty == "String" {
            return "rt_string *"
        }
        if ty == "Bytes" {
            return "xrt_bytes_obj *"
        }
        if ty == "AtomicInt" {
            return "xrt_atomic_int *"
        }
        if ty == "AtomicBool" {
            return "xrt_atomic_bool *"
        }
        if ty == "AtomicRef" || ty.indexOf("AtomicRef<") == 0 {
            return "xrt_atomic_ref *"
        }
        if ty == "Channel" || ty.indexOf("Channel<") == 0 {
            return "xrt_channel *"
        }
        if ty == "Mutex" || ty.indexOf("Mutex<") == 0 {
            return "xrt_mutex *"
        }
        if ty == "Task" || ty.indexOf("Task<") == 0 {
            return "xrt_task *"
        }
        if ty == "TaskGroup" {
            return "xrt_task_group *"
        }
        if ty == "Context" {
            return "xrt_context *"
        }
        if ty == "TaskError" || ty == "CancelledError" {
            return "int64_t"
        }
        if ty == "Bool" {
            return "int"
        }
        if ty == "Char" {
            return "int32_t"
        }
        if ty == "Double" || ty == "Float" {
            return "double"
        }
        if ty == "Long" || ty == "Int64" || ty == "Int32" {
            return "int64_t"
        }
        if ty == "Int128" {
            return "__int128"
        }
        if ty == "Void" || ty == "void" || ty == "Unit" {
            return "void"
        }
        if ty == "UInt16" {
            return "int64_t"
        }
        if self.isFunctionType(ty) {
            return "xn_closure"
        }
        if self.isArray(ty) || ty == "List<Int>" {
            return self.arrayCName(ty) + " *"
        }
        if ty == "Map<String,Int>" {
            return "xn_map_s_i *"
        }
        if ty == "Map<Int,Int>" {
            return "xn_map_i_i *"
        }
        if self.isMap(ty) {
            return "xn_map_g *"
        }
        if ty == "Set<String>" {
            return "xn_set_s *"
        }
        if self.isSet(ty) {
            return "xn_set_g *"
        }
        if ty == "Result<Int,String>" {
            return "xn_Result_Int_String"
        }
        if self.isResult(ty) {
            return "xn_Result"
        }
        if self.isClass(ty) {
            return "xn_Cls_" + ty + " *"
        }
        if self.isDataEnum(ty) {
            return "xn_Cls_" + ty + " *"
        }
        if self.isEnumName(ty) {
            return "int64_t"
        }
        if self.isProtocol(ty) {
            return "void *"
        }
        self.fail("unsupported type: " + ty)
        return "int64_t"
    }

    Bool isGenericResult(String ty) {
        return self.isResult(ty) && ty != "Result<Int,String>"
    }

    String resultInitField(String ty, String val) {
        String vt = self.resultValue(ty)
        if vt == "Int" || vt == "Int32" || vt == "Int64" || vt == "Long" || vt == "Bool" || vt == "Char" {
            return ".i = (int64_t)(" + val + ")"
        }
        if vt == "Double" {
            return ".d = (double)(" + val + ")"
        }
        if vt == "Int128" {
            return ".q = (__int128)(" + val + ")"
        }
        if vt == "String" {
            return ".s = (rt_string *)(" + val + ")"
        }
        if vt.startsWith("Result<") {
            return ".p = xn_box_result(" + val + ")"
        }
        return ".p = (void *)(" + val + ")"
    }

    String resultValueExpr(String ty, String bv) {
        String vt = self.resultValue(ty)
        if vt == "Int" || vt == "Int32" || vt == "Int64" || vt == "Long" || vt == "Bool" || vt == "Char" {
            return "(" + bv + ").i"
        }
        if vt == "Double" {
            return "(" + bv + ").d"
        }
        if vt == "Int128" {
            return "(" + bv + ").q"
        }
        if vt == "String" {
            return "(" + bv + ").s"
        }
        if vt == "Result<Int,String>" {
            return "(*(xn_Result_Int_String *)(" + bv + ").p)"
        }
        if vt.startsWith("Result<") {
            return "(*(xn_Result *)(" + bv + ").p)"
        }
        return "(" + bv + ").p"
    }

    Bool isResult(String ty) {
        return ty.length() > 8 && ty.substring(0, 7) == "Result<"
    }

    String resultValue(String ty) {
        String inner = ty.substring(7, ty.length() - 8)
        List<String> parts = splitTop(inner)
        if parts.length() >= 1 {
            return parts.get(0).trim()
        }
        return "Any"
    }

    String resultError(String ty) {
        String inner = ty.substring(7, ty.length() - 8)
        List<String> parts = splitTop(inner)
        if parts.length() >= 2 {
            return parts.get(1).trim()
        }
        return "Any"
    }

    Bool isArray(String ty) {
        return (ty.length() >= 2 && ty.substring(ty.length() - 2, 2) == "[]") ||
            (ty.length() > 6 && ty.substring(0, 5) == "List<")
    }

    String elementType(String ty) {
        if ty.length() >= 2 && ty.substring(ty.length() - 2, 2) == "[]" {
            return ty.substring(0, ty.length() - 2)
        }
        if ty.length() > 6 && ty.substring(0, 5) == "List<" {
            return ty.substring(5, ty.length() - 6)
        }
        return "Any"
    }

    String curFieldType(String fname) {
        if self.curClass == "" {
            return "Any"
        }
        return self.fieldType(self.curClass, fname)
    }

    String topFieldType(String fname) {
        Int i = 0
        while i < self.program.kids.length() {
            AstNode n = self.program.kids.get(i)
            if n.kind == "TopField" {
                List<String> parts = n.text.split(" ")
                if parts.length() >= 2 && parts.get(1) == fname {
                    return parts.get(0)
                }
            }
            i = i + 1
        }
        return "Any"
    }

    String pathType(String path) {
        Int dot = path.indexOf(".")
        if dot < 0 {
            if path == "self" {
                return self.curClass
            }
            if path == "Bytes" {
                return "Bytes"
            }
            if self.isClass(path) {
                return path
            }
            String vt = self.findVar(path)
            if vt != "Any" {
                return vt
            }
            String ft = self.curFieldType(path)
            if ft != "Any" {
                return ft
            }
            return self.topFieldType(path)
        }
        String head = path.substring(0, dot)
        String rest = path.substring(dot + 1, path.length() - dot - 1)
        String bt = self.pathType(head)
        while bt != "Any" && rest.length() > 0 {
            Int d = rest.indexOf(".")
            String seg = rest
            if d >= 0 {
                seg = rest.substring(0, d)
                rest = rest.substring(d + 1, rest.length() - d - 1)
            } else {
                rest = ""
            }
            bt = self.fieldType(bt, seg)
        }
        return bt
    }

    String pathExpr(String path) {
        Int dot = path.indexOf(".")
        if dot < 0 {
            return self.nameExpr(path)
        }
        String b = self.nameExpr(path.substring(0, dot))
        String rest = path.substring(0, dot)
        rest = path.substring(dot + 1, path.length() - dot - 1)
        while rest.length() > 0 {
            Int d = rest.indexOf(".")
            String seg = rest
            if d >= 0 {
                seg = rest.substring(0, d)
                rest = rest.substring(d + 1, rest.length() - d - 1)
            } else {
                rest = ""
            }
            b = b + "->" + seg
        }
        return b
    }


    String arrayCName(String ty) {
        String et = self.elementType(ty)
        if et == "Int" || et == "Long" || et == "Int64" || et == "UInt16" || et == "Bool" || et == "Char" || (self.isEnumName(et) && !self.isDataEnum(et)) {
            return "xn_arr_i"
        }
        if self.isDataEnum(et) {
            return "xn_arr_o"
        }
        if et == "Double" {
            return "xn_arr_d"
        }
        if et == "String" {
            return "xn_arr_s"
        }
        if self.isResult(et) {
            return "xn_arr_r"
        }
        return "xn_arr_o"
    }

    String arrayNew(String ty, Int cap) {
        return self.arrayCName(ty) + "_new(" + str(cap) + ")"
    }

    String arrayPush(String ty, String arr, String val) {
        return self.arrayCName(ty) + "_push(" + arr + ", " + val + ")"
    }

    String arrayGet(String ty, String arr, String idx) {
        String ac = self.arrayCName(ty)
        String call = ac + "_get(" + arr + ", " + idx + ")"
        if ac == "xn_arr_o" {
            String elementType = self.elementType(ty)
            if self.isProtocol(elementType) || elementType == "Any" || elementType == "Object" {
                return call
            }
            if elementType == "Bytes" {
                return "((xrt_bytes_obj *)" + call + ")"
            }
            if self.isArray(elementType) {
                return "((" + self.arrayCName(elementType) + " *)" + call + ")"
            }
            if self.isMap(elementType) {
                return "((xn_map_g *)" + call + ")"
            }
            if self.isSet(elementType) {
                return "((xn_set_g *)" + call + ")"
            }
            return "((xn_Cls_" + elementType + " *)" + call + ")"
        }
        return call
    }

    String nameExpr(String name) {
        if name == "self" {
            return "self"
        }
        if self.findVar(name) != "Any" || self.topFieldType(name) != "Any" {
            return name
        }
        if self.curFieldType(name) != "Any" {
            return "self->" + name
        }
        return name
    }

    String resultValueCExpr(String ty, String bv) {
        String vt = self.resultValue(ty)
        String base = self.resultValueExpr(ty, bv)
        if self.isArray(vt) || self.isMap(vt) || self.isSet(vt) ||
           self.isClass(vt) || self.isDataEnum(vt) || self.isProtocol(vt) ||
           vt == "Bytes" {
            return "((" + self.ctype(vt) + ")" + base + ")"
        }
        return base
    }

    Bool isGcRefType(String ty) {
        if ty == "String" || ty == "Bytes" || ty == "Any" {
            return true
        }
        if self.isArray(ty) || self.isMap(ty) || self.isSet(ty) {
            return true
        }
        if self.isClass(ty) || self.isDataEnum(ty) || self.isProtocol(ty) {
            return true
        }
        return false
    }

    Bool isMap(String ty) {
        return ty.length() > 5 && ty.substring(0, 4) == "Map<"
    }

    Bool isSet(String ty) {
        return ty.length() > 5 && ty.substring(0, 4) == "Set<"
    }

    String mapValue(String ty) {
        String inner = ty.substring(4, ty.length() - 5)
        List<String> parts = splitTop(inner)
        if parts.length() >= 2 {
            return parts.get(1).trim()
        }
        return "Any"
    }

    String mapKey(String ty) {
        String inner = ty.substring(4, ty.length() - 5)
        List<String> parts = splitTop(inner)
        if parts.length() >= 1 {
            return parts.get(0).trim()
        }
        return "Any"
    }

    Bool isGenericMap(String ty) {
        return self.isMap(ty) && ty != "Map<String,Int>" && ty != "Map<Int,Int>"
    }

    Bool isGenericSet(String ty) {
        return self.isSet(ty) && ty != "Set<Int>" && ty != "Set<String>"
    }

    String setElementOf(String ty) {
        if self.isSet(ty) {
            return ty.substring(4, ty.length() - 5)
        }
        return "Any"
    }

    String cMangle(String ty) {
        String res = ""
        Int i = 0
        while i < ty.length() {
            String c = ty.substring(i, 1)
            String alpha = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz_"
            if alpha.indexOf(c) >= 0 {
                res = res + c
            } else {
                res = res + "_"
            }
            i = i + 1
        }
        return res
    }

    String genericMapSuffix(String ty) {
        return self.cMangle(ty)
    }

    String genericMapKeysName(String ty) {
        return "xn_map_g_" + self.genericMapSuffix(ty) + "_keys"
    }

    String genericMapValuesName(String ty) {
        return "xn_map_g_" + self.genericMapSuffix(ty) + "_values"
    }

    String genericMapEntriesName(String ty) {
        return "xn_map_g_" + self.genericMapSuffix(ty) + "_entries"
    }

    String entryClassName(String keyTy, String valTy) {
        return "Entry__" + self.cMangle(keyTy) + "_" + self.cMangle(valTy)
    }

    Bool containsGeneric(List<String> xs, String v) {
        Int i = 0
        while i < xs.length() {
            if xs.get(i) == v {
                return true
            }
            i = i + 1
        }
        return false
    }

    Void registerGenericMap(String ty) {
        if ty == "Map<String,Int>" || ty == "Map<Int,Int>" {
            return
        }
        if !self.containsGeneric(self.genericMaps, ty) {
            self.genericMaps.push(ty)
        }
    }

    Void registerGenericSet(String ty) {
        if !self.containsGeneric(self.genericSets, ty) {
            self.genericSets.push(ty)
        }
    }

    String baseType(String ty) {
        if ty.length() > 1 && ty.substring(ty.length() - 1, 1) == "?" {
            return ty.substring(0, ty.length() - 1)
        }
        return ty
    }

    String kindOf(String ty) {
        String b = self.baseType(ty)
        if b == "Int" || b == "Long" || b == "Int64" || b == "Int32" || b == "UInt16" || b == "Bool" || b == "Char" {
            return "0"
        }
        if b == "String" {
            return "1"
        }
        if b == "Double" {
            return "2"
        }
        if self.isArray(b) || self.isMap(b) || self.isSet(b) {
            return "3"
        }
        if b == "Bytes" || self.isClass(b) || self.isProtocol(b) || self.isDataEnum(b) {
            return "3"
        }
        if self.isEnumName(b) {
            return "0"
        }
        return "-1"
    }

    String encodeOf(String ty, String expr) {
        String k = self.kindOf(ty)
        if k == "0" {
            return "(void *)(intptr_t)(" + expr + ")"
        }
        if k == "1" || k == "3" {
            return "(void *)(" + expr + ")"
        }
        if k == "2" {
            return "xn_double_to_ptr(" + expr + ")"
        }
        return "0"
    }

    String decodeOf(String ty, String expr) {
        String b = self.baseType(ty)
        String k = self.kindOf(ty)
        if k == "0" {
            return "((int64_t)(intptr_t)(" + expr + "))"
        }
        if k == "1" {
            return "((rt_string *)(" + expr + "))"
        }
        if k == "2" {
            return "xn_ptr_to_double(" + expr + ")"
        }
        if k == "3" {
            return "((" + self.ctype(b) + ")(" + expr + "))"
        }
        return "0"
    }

    String readTypeAt(String text, Int start) {
        Int depth = 0
        Int i = start
        while i < text.length() {
            String c = text.substring(i, 1)
            if c == "<" {
                depth = depth + 1
            } else if c == ">" {
                depth = depth - 1
                if depth == 0 {
                    return text.substring(start, i - start + 1)
                }
            }
            i = i + 1
        }
        return ""
    }

    Void scanGenericTypeText(String text) {
        Int m = text.indexOf("Map<")
        if m >= 0 {
            String ty = self.readTypeAt(text, m)
            if ty != "" {
                self.registerGenericMap(ty)
            }
        }
        Int st = text.indexOf("Set<")
        if st >= 0 {
            String ty = self.readTypeAt(text, st)
            if ty != "" {
                self.registerGenericSet(ty)
            }
        }
    }

    Void collectGenericTypes(AstNode n) {
        if (n.kind == "Func" || n.kind == "Class" || n.kind == "Struct") && hasTypeParams(n) {
            return
        }
        if n.kind == "Local" || n.kind == "Param" || n.kind == "Ret" || n.kind == "Field" ||
           n.kind == "New" || n.kind == "Cast" || n.kind == "TypeArgs" || n.kind == "Base" ||
           n.kind == "Implements" {
            self.scanGenericTypeText(n.text)
        }
        Int i = 0
        while i < n.kids.length() {
            self.collectGenericTypes(n.kids.get(i))
            i = i + 1
        }
    }

    Bool isFunctionType(String ty) {
        Int p = ty.indexOf("(")
        return p > 0 && ty.length() > p + 1 && ty.substring(ty.length() - 1, 1) == ")"
    }

    String fnRetType(String ty) {
        Int p = ty.indexOf("(")
        if p > 0 {
            return ty.substring(0, p)
        }
        return "Any"
    }

    List<String> fnParams(String ty) {
        List<String> res = []
        Int p = ty.indexOf("(")
        if p <= 0 || ty.substring(ty.length() - 1, 1) != ")" {
            return res
        }
        String inner = ty.substring(p + 1, ty.length() - p - 2)
        if inner.trim() == "" {
            return res
        }
        List<String> raw = splitTop(inner)
        Int i = 0
        while i < raw.length() {
            res.push(raw.get(i).trim())
            i = i + 1
        }
        return res
    }

    Int lambdaIndex(AstNode n) {
        Int i = 0
        while i < self.lambdas.length() {
            if self.lambdas.get(i) == n {
                return i
            }
            i = i + 1
        }
        return -1
    }

    AstNode findFunctionNode(String name) {
        Int i = 0
        while i < self.program.kids.length() {
            AstNode n = self.program.kids.get(i)
            if n.kind == "Func" && n.text == name {
                return n
            }
            i = i + 1
        }
        return new AstNode("None", "", 1, 1)
    }

    String callParamType(String name, Int argIndex) {
        AstNode f = self.findFunctionNode(name)
        if f.kind != "Func" {
            return ""
        }
        List<AstNode> ps = self.paramsOf(f)
        if argIndex < 0 || argIndex >= ps.length() {
            return ""
        }
        List<String> parts = ps.get(argIndex).text.split(" ")
        if parts.length() >= 2 {
            return parts.get(0)
        }
        return ""
    }

    String ctorParamType(String cls, Int argIndex) {
        AstNode c = self.classNode(cls)
        if c.kind == "error" {
            return ""
        }
        AstNode ctor = self.ctorOf(c)
        if ctor.kind != "Ctor" {
            return ""
        }
        List<AstNode> ps = self.paramsOf(ctor)
        if argIndex < 0 || argIndex >= ps.length() {
            return ""
        }
        List<String> parts = ps.get(argIndex).text.split(" ")
        if parts.length() >= 2 {
            return parts.get(0)
        }
        return ""
    }

    Void registerLambda(AstNode lam, String ty) {
        if ty == "" || self.lambdaIndex(lam) >= 0 {
            return
        }
        self.lambdas.push(lam)
        self.lambdaTypes.push(ty)
        self.lambdaCaptures.push("")
        self.lambdaCaptureTypes.push("")
        self.lambdaCaptureScanned.push("0")
        self.lambdaOwners.push("")
        self.lambdaModes.push("")
    }

    Void collectReturnLambdas(AstNode n, String retTy) {
        if n.kind == "Return" {
            if n.kids.length() > 0 {
                self.collectLambdas(n.kids.get(0), retTy)
            }
            return
        }
        if n.kind == "Lambda" {
            return
        }
        Int i = 0
        while i < n.kids.length() {
            self.collectReturnLambdas(n.kids.get(i), retTy)
            i = i + 1
        }
    }

    String syntacticType(AstNode n) {
        if n.kind == "Int" { return "Int" }
        if n.kind == "Long" { return "Long" }
        if n.kind == "Double" { return "Double" }
        if n.kind == "Bool" { return "Bool" }
        if n.kind == "Char" { return "Char" }
        if n.kind == "String" { return "String" }
        if n.kind == "Cast" { return n.text }
        if n.kind == "Unary" && n.kids.length() > 0 { return self.syntacticType(n.kids.get(0)) }
        if n.kind == "Binary" && n.kids.length() > 1 {
            if n.text == "==" || n.text == "!=" || n.text == "<" || n.text == "<=" ||
               n.text == ">" || n.text == ">=" || n.text == "&&" || n.text == "||" {
                return "Bool"
            }
            if self.syntacticType(n.kids.get(0)) == "Double" || self.syntacticType(n.kids.get(1)) == "Double" {
                return "Double"
            }
            return "Int"
        }
        if n.kind == "Call" && n.text == "Ok" && n.kids.length() > 0 {
            return self.syntacticType(n.kids.get(0))
        }
        return "Int"
    }

    String spawnReturnType(AstNode n) {
        if n.kind == "Return" && n.kids.length() > 0 {
            AstNode v = n.kids.get(0)
            if v.kind == "Call" && v.text == "Ok" && v.kids.length() > 0 {
                return self.syntacticType(v.kids.get(0))
            }
        }
        Int i = 0
        while i < n.kids.length() {
            String r = self.spawnReturnType(n.kids.get(i))
            if r != "" {
                return r
            }
            i = i + 1
        }
        return ""
    }

    String spawnLambdaType(AstNode lam) {
        String vt = self.spawnReturnType(lam)
        if vt == "" {
            vt = "Int"
        }
        return "Result<" + vt + ",TaskError>()"
    }

    String lambdaFirstParamType(AstNode lam) {
        Int i = 0
        while i < lam.kids.length() {
            AstNode p = lam.kids.get(i)
            if p.kind == "Param" {
                List<String> pp = p.text.split(" ")
                if pp.length() >= 2 {
                    return pp.get(0)
                }
            }
            i = i + 1
        }
        return "Int"
    }

    Bool lambdaHasParams(AstNode lam) {
        Int i = 0
        while i < lam.kids.length() {
            if lam.kids.get(i).kind == "Param" {
                return true
            }
            i = i + 1
        }
        return false
    }

    Void setLambdaMode(AstNode lam, String mode) {
        Int li = self.lambdaIndex(lam)
        if li >= 0 {
            self.lambdaModes.set(li, mode)
        }
    }

    // 方法形参类型，用于给 lambda 实参补上下文；此阶段类型已完成实例化。
    String methodParamTypeOf(String recvType, String mname, Int argIndex) {
        if recvType == "" || recvType == "Any" {
            return ""
        }
        AstNode c = self.classNode(recvType)
        if c.kind != "None" {
            Int i = 0
            while i < c.kids.length() {
                AstNode m = c.kids.get(i)
                if m.kind == "Method" && m.text == mname {
                    List<AstNode> ps = self.paramsOf(m)
                    if argIndex < 0 || argIndex >= ps.length() {
                        return ""
                    }
                    List<String> parts = ps.get(argIndex).text.split(" ")
                    if parts.length() >= 2 {
                        return parts.get(0)
                    }
                }
                i = i + 1
            }
            return ""
        }
        Int pi = 0
        while pi < self.program.kids.length() {
            AstNode pn = self.program.kids.get(pi)
            if pn.kind == "Protocol" && pn.text == recvType {
                Int i = 0
                while i < pn.kids.length() {
                    AstNode sig = pn.kids.get(i)
                    if sig.kind == "Sig" && sig.text == mname {
                        List<AstNode> ps = self.paramsOf(sig)
                        if argIndex < 0 || argIndex >= ps.length() {
                            return ""
                        }
                        List<String> parts = ps.get(argIndex).text.split(" ")
                        if parts.length() >= 2 {
                            return parts.get(0)
                        }
                    }
                    i = i + 1
                }
            }
            pi = pi + 1
        }
        return ""
    }

    // 为 lambda 上下文补类型：只用声明信息（Name/Member/New），不求值。
    String lambdaExprType(AstNode n) {
        if n.kind == "Int" || n.kind == "Int32" || n.kind == "Int64" { return "Int" }
        if n.kind == "Long" { return "Long" }
        if n.kind == "Double" || n.kind == "Float" { return "Double" }
        if n.kind == "Bool" { return "Bool" }
        if n.kind == "Char" { return "Char" }
        if n.kind == "String" { return "String" }
        if n.kind == "Null" { return "Null" }
        if n.kind == "New" { return n.text }
        if n.kind == "Name" {
            Int vi = self.varIndex(n.text)
            if vi >= 0 { return self.varTypes.get(vi) }
            return "Any"
        }
        if n.kind == "Member" && n.kids.length() > 0 {
            String recv = self.lambdaExprType(n.kids.get(0))
            if recv != "Any" {
                String ft = self.fieldType(recv, n.text)
                if ft != "Any" { return ft }
            }
        }
        if n.kind == "MethodCall" && n.kids.length() > 0 {
            AstNode c = self.classNode(self.lambdaExprType(n.kids.get(0)))
            if c.kind != "None" {
                Int i = 0
                while i < c.kids.length() {
                    AstNode m = c.kids.get(i)
                    if m.kind == "Method" && m.text == n.text {
                        return self.retNode(m).text
                    }
                    i = i + 1
                }
            }
        }
        return "Any"
    }

    String lambdaPathType(String path) {
        List<String> parts = path.split(".")
        if parts.length() == 0 { return "Any" }
        String current = "Any"
        Int vi = self.varIndex(parts.get(0).trim())
        if vi >= 0 { current = self.varTypes.get(vi) }
        if current == "Any" {
            AstNode c = self.classNode(parts.get(0).trim())
            if c.kind != "None" { current = parts.get(0).trim() }
        }
        Int pi = 1
        while pi < parts.length() && current != "Any" {
            current = self.fieldType(current, parts.get(pi).trim())
            pi = pi + 1
        }
        return current
    }

    Void collectLambdaScope(AstNode n) {
        if n.kind == "Param" || n.kind == "Local" || n.kind == "Field" {
            List<String> parts = n.text.split(" ")
            if parts.length() >= 2 {
                self.addVar(parts.get(0), parts.get(1))
            }
        }
        Int i = 0
        while i < n.kids.length() {
            self.collectLambdaScope(n.kids.get(i))
            i = i + 1
        }
    }

    Void collectLambdas(AstNode n, String expected) {
        if (n.kind == "Func" || n.kind == "Class" || n.kind == "Struct") && hasTypeParams(n) {
            return
        }
        if n.kind == "Class" || n.kind == "Struct" {
            String oldSelfType = self.lambdaSelfType
            self.lambdaSelfType = n.text
            Int ci = 0
            while ci < n.kids.length() {
                self.collectLambdas(n.kids.get(ci), "")
                ci = ci + 1
            }
            self.lambdaSelfType = oldSelfType
            return
        }
        if n.kind == "Func" || n.kind == "Method" || n.kind == "Ctor" {
            String retTy = self.retNode(n).text
            Int ri = 0
            while ri < n.kids.length() {
                if n.kids.get(ri).kind == "Block" {
                    self.collectReturnLambdas(n.kids.get(ri), retTy)
                }
                ri = ri + 1
            }
            Int mark = self.vars.length()
            if n.kind == "Method" && self.lambdaSelfType != "" {
                self.addVar(self.lambdaSelfType, "self")
            }
            self.collectLambdaScope(n)
            Int fi = 0
            while fi < n.kids.length() {
                self.collectLambdas(n.kids.get(fi), "")
                fi = fi + 1
            }
            self.popTo(mark)
            return
        }
        if n.kind == "Lambda" {
            self.registerLambda(n, expected)
            if expected != "" {
                Int ri = 0
                while ri < n.kids.length() {
                    if n.kids.get(ri).kind == "Block" {
                        self.collectReturnLambdas(n.kids.get(ri), self.fnRetType(expected))
                    }
                    ri = ri + 1
                }
            }
            Int i = 0
            while i < n.kids.length() {
                self.collectLambdas(n.kids.get(i), "")
                i = i + 1
            }
            return
        }
        if n.kind == "MethodCall" {
            if n.text == "withLock" && n.kids.length() > 1 {
                AstNode lam = n.kids.get(1)
                String exp = "Unit(" + self.lambdaFirstParamType(lam) + ")"
                self.collectLambdas(lam, exp)
                self.setLambdaMode(lam, "lock")
                self.collectLambdas(n.kids.get(0), "")
                return
            }
            if n.text == "spawn" && n.kids.length() > 1 {
                AstNode lam = n.kids.get(1)
                self.collectLambdas(lam, self.spawnLambdaType(lam))
                self.setLambdaMode(lam, "task")
                self.collectLambdas(n.kids.get(0), "")
                return
            }
            String recvTy = ""
            if n.kids.length() > 0 {
                recvTy = self.lambdaExprType(n.kids.get(0))
            }
            Int argIndex = 0
            Int mi = 1
            while mi < n.kids.length() {
                AstNode arg = n.kids.get(mi)
                if arg.kind == "TypeArgs" {
                    mi = mi + 1
                    continue
                }
                String exp = self.methodParamTypeOf(recvTy, n.text, argIndex)
                self.collectLambdas(arg, exp)
                argIndex = argIndex + 1
                mi = mi + 1
            }
            self.collectLambdas(n.kids.get(0), "")
            return
        }
        if n.kind == "Local" {
            List<String> parts = n.text.split(" ")
            String exp = ""
            if parts.length() >= 2 && self.isFunctionType(parts.get(0)) {
                exp = parts.get(0)
            }
            if n.kids.length() > 0 {
                self.collectLambdas(n.kids.get(0), exp)
            }
            return
        }
        if n.kind == "New" {
            Int i = 0
            while i < n.kids.length() {
                self.collectLambdas(n.kids.get(i), self.ctorParamType(n.text, i))
                i = i + 1
            }
            return
        }
        if n.kind == "Call" {
            Int dn = lastDot(n.text)
            if dn >= 0 {
                String dm = n.text.substring(dn + 1, n.text.length() - dn - 1)
                String recvText = n.text.substring(0, dn)
                if dm == "withLock" && n.kids.length() > 0 {
                    AstNode lam = n.kids.get(0)
                    self.collectLambdas(lam, "Unit(" + self.lambdaFirstParamType(lam) + ")")
                    self.setLambdaMode(lam, "lock")
                    return
                }
                if dm == "spawn" && n.kids.length() > 0 {
                    AstNode lam = n.kids.get(0)
                    self.collectLambdas(lam, self.spawnLambdaType(lam))
                    self.setLambdaMode(lam, "task")
                    return
                }
                String recvTy = self.lambdaPathType(recvText)
                if recvTy != "Any" {
                    Int argIndex = 0
                    while argIndex < n.kids.length() {
                        self.collectLambdas(n.kids.get(argIndex),
                            self.methodParamTypeOf(recvTy, dm, argIndex))
                        argIndex = argIndex + 1
                    }
                    return
                }
            }
            Int i = 0
            while i < n.kids.length() {
                self.collectLambdas(n.kids.get(i), self.callParamType(n.text, i))
                i = i + 1
            }
            return
        }
        Int i = 0
        while i < n.kids.length() {
            self.collectLambdas(n.kids.get(i), "")
            i = i + 1
        }
    }

    List<String> splitCaps(String s) {
        if s == "" {
            List<String> empty = []
            return empty
        }
        return s.split("|")
    }

    String joinCaps(List<String> xs) {
        String s = ""
        Int i = 0
        while i < xs.length() {
            if i > 0 {
                s = s + "|"
            }
            s = s + xs.get(i)
            i = i + 1
        }
        return s
    }

    Bool listHas(List<String> xs, String v) {
        Int i = 0
        while i < xs.length() {
            if xs.get(i) == v {
                return true
            }
            i = i + 1
        }
        return false
    }

    Void collectShadows(AstNode n, List<String> out) {
        if n.kind == "Local" {
            List<String> parts = n.text.split(" ")
            if parts.length() >= 2 && !self.listHas(out, parts.get(1)) {
                out.push(parts.get(1))
            }
        }
        if n.kind == "ForIn" || n.kind == "ForRange" {
            if n.text.trim() != "" {
                List<String> parts = n.text.trim().split(" ")
                if parts.length() >= 1 && !self.listHas(out, parts.get(parts.length() - 1)) {
                    out.push(parts.get(parts.length() - 1))
                }
            }
        }
        Int i = 0
        while i < n.kids.length() {
            self.collectShadows(n.kids.get(i), out)
            i = i + 1
        }
    }

    Bool containsVarUse(AstNode n, String name) {
        if n.kind == "Name" && n.text == name {
            return true
        }
        if n.kind == "Call" && (n.text == name || n.text.startsWith(name + ".")) {
            return true
        }
        Int i = 0
        while i < n.kids.length() {
            if self.containsVarUse(n.kids.get(i), name) {
                return true
            }
            i = i + 1
        }
        return false
    }

    Void ensureLambdaCaptures(Int li, AstNode lam) {
        if li < 0 || li >= self.lambdaCaptures.length() {
            return
        }
        if self.lambdaCaptureScanned.get(li) == "1" {
            return
        }
        List<String> params = []
        Int i = 0
        while i < lam.kids.length() {
            AstNode k = lam.kids.get(i)
            if k.kind == "Param" {
                List<String> pp = k.text.split(" ")
                if pp.length() >= 2 {
                    params.push(pp.get(1))
                }
            }
            i = i + 1
        }
        List<String> shadows = []
        i = 0
        while i < lam.kids.length() {
            if lam.kids.get(i).kind == "Block" {
                self.collectShadows(lam.kids.get(i), shadows)
            }
            i = i + 1
        }
        List<String> names = self.splitCaps(self.lambdaCaptures.get(li))
        List<String> types = self.splitCaps(self.lambdaCaptureTypes.get(li))
        i = self.vars.length() - 1
        while i >= 0 {
            String vn = self.vars.get(i)
            if !self.listHas(params, vn) && !self.listHas(shadows, vn) &&
               !self.listHas(names, vn) && self.containsVarUse(lam, vn) {
                names.push(vn)
                types.push(self.varTypes.get(i))
            }
            i = i - 1
        }
        self.lambdaCaptures.set(li, self.joinCaps(names))
        self.lambdaCaptureTypes.set(li, self.joinCaps(types))
        self.lambdaCaptureScanned.set(li, "1")
    }

    String lambdaName(AstNode n) {
        Int i = self.lambdaIndex(n)
        if i < 0 {
            return "xn_lambda_missing"
        }
        return "xn_lambda_" + str(i)
    }

    String fnPtrDecl(String ty, String name) {
        return "xn_closure " + name
    }

    Bool ffiSpecial(String name) {
        return name == "diagnoseRaw" || name == "exitRaw" ||
            name == "nowMonoRaw" || name == "nowWallRaw" ||
            name == "resourceExistsRaw" || name == "resourceCountRaw" ||
            name == "readResourceTextRaw" || name == "fileExistsRaw" ||
            name == "readFile" || name == "listFiles" || name == "platformRaw" ||
            name == "readFileTextRaw" || name == "readFileTextError"
    }

    Bool ffiHardProto(String cname) {
        return cname == "xdkc_p_resource_exists" ||
            cname == "xdkc_p_read_resource_text" ||
            cname == "xdkc_p_resource_count" ||
            cname == "xdkc_read_file_text" ||
            cname == "xdkc_read_file_text_error" ||
            cname == "xdkc_diagnose_rc" ||
            cname == "xdkc_exit_rc" ||
            cname == "xdkc_now_mono_ms" ||
            cname == "xdkc_now_wall_ms"
    }

    Bool ffiTypeOk(String ty) {
        return ty == "Int" || ty == "Int32" || ty == "Int64" || ty == "Long" ||
            ty == "UInt16" || ty == "Bool" || ty == "Double" || ty == "Float" ||
            ty == "String" || ty == "Bytes" || ty == "Context" ||
            ty == "void" || ty == "Void" || ty == "Unit"
    }

    String ffiMiniType(String ty) {
        if ty == "Context" {
            return "void *"
        }
        if ty == "Bytes" {
            return "xrt_bytes_obj *"
        }
        if ty == "String" {
            return "rt_string *"
        }
        if ty == "Double" {
            return "double"
        }
        if ty == "Float" {
            return "double"
        }
        if ty == "Bool" {
            return "int"
        }
        if ty == "void" || ty == "Void" || ty == "Unit" {
            return "void"
        }
        return "int64_t"
    }

    String ffiAbiType(String ty) {
        if ty == "String" {
            return "const char *"
        }
        if ty == "Bytes" {
            return "const unsigned char *"
        }
        if ty == "Context" {
            return "void *"
        }
        if ty == "Int32" || ty == "Bool" {
            return "int32_t"
        }
        if ty == "Double" {
            return "double"
        }
        if ty == "Float" {
            return "float"
        }
        if ty == "void" || ty == "Void" || ty == "Unit" {
            return "void"
        }
        return "int64_t"
    }

    Int ffiParamCount(Int idx) {
        if idx < 0 || idx >= self.ffiCallSpecs.length() || self.ffiCallSpecs.get(idx) == "" {
            return 0
        }
        return self.ffiCallSpecs.get(idx).split(";").length()
    }

    String ffiParamType(Int idx, Int p) {
        if idx < 0 || idx >= self.ffiCallSpecs.length() || self.ffiCallSpecs.get(idx) == "" {
            return ""
        }
        List<String> segs = self.ffiCallSpecs.get(idx).split(";")
        if p < 0 || p >= segs.length() {
            return ""
        }
        List<String> parts = segs.get(p).split(":")
        if parts.length() >= 3 {
            return parts.get(2)
        }
        return ""
    }

    String ffiParamName(Int idx, Int p) {
        if idx < 0 || idx >= self.ffiCallSpecs.length() || self.ffiCallSpecs.get(idx) == "" {
            return ""
        }
        List<String> segs = self.ffiCallSpecs.get(idx).split(";")
        if p < 0 || p >= segs.length() {
            return ""
        }
        List<String> parts = segs.get(p).split(":")
        if parts.length() >= 1 {
            return parts.get(0)
        }
        return ""
    }

    String ffiErrParam(Int idx) {
        if idx < 0 || idx >= self.ffiCallErrParams.length() {
            return ""
        }
        return self.ffiCallErrParams.get(idx)
    }

    Int ffiErrParamIndex(Int idx) {
        String ep = self.ffiErrParam(idx)
        if ep == "" {
            return -1
        }
        Int n = self.ffiParamCount(idx)
        Int p = 0
        while p < n {
            if self.ffiParamName(idx, p) == ep {
                return p
            }
            p = p + 1
        }
        return -1
    }

    Bool ffiEntryOk(Int idx) {
        if idx < 0 || idx >= self.ffiCallNames.length() {
            return false
        }
        if !self.ffiTypeOk(self.ffiCallRets.get(idx)) {
            return false
        }
        Int n = self.ffiParamCount(idx)
        Int p = 0
        while p < n {
            if !self.ffiTypeOk(self.ffiParamType(idx, p)) {
                return false
            }
            p = p + 1
        }
        return true
    }

    String ffiAbiProto(Int idx) {
        String cname = self.ffiCallCNames.get(idx)
        String ret = self.ffiAbiType(self.ffiCallRets.get(idx))
        String sig = "extern " + ret + " " + cname + "("
        Int n = self.ffiParamCount(idx)
        Int epi = self.ffiErrParamIndex(idx)
        if n == 0 {
            sig = sig + "void"
        }
        Int p = 0
        while p < n {
            if p > 0 {
                sig = sig + ", "
            }
            String ty = self.ffiParamType(idx, p)
            if p == epi {
                sig = sig + "int32_t *a" + str(p)
            } else if ty == "String" {
                sig = sig + "const char *a" + str(p) + "_bytes, size_t a" + str(p) + "_len"
            } else if ty == "Bytes" {
                sig = sig + "const unsigned char *a" + str(p) + "_data, size_t a" + str(p) + "_len"
            } else {
                sig = sig + self.ffiAbiType(ty) + " a" + str(p)
            }
            p = p + 1
        }
        return sig + ");"
    }

    String ffiWrapperSig(Int idx) {
        String name = self.ffiCallNames.get(idx)
        String ret = self.ffiMiniType(self.ffiCallRets.get(idx))
        String sig = "static " + ret + " xn_ffi_" + name + "("
        Int n = self.ffiParamCount(idx)
        Int epi = self.ffiErrParamIndex(idx)
        if n == 0 {
            sig = sig + "void"
        }
        Int p = 0
        while p < n {
            if p > 0 {
                sig = sig + ", "
            }
            if p == epi {
                sig = sig + "int64_t *a" + str(p)
            } else {
                sig = sig + self.ffiMiniType(self.ffiParamType(idx, p)) + " a" + str(p)
            }
            p = p + 1
        }
        return sig + ")"
    }

    String ffiWrapperArgs(Int idx) {
        String args = ""
        Int n = self.ffiParamCount(idx)
        Int epi = self.ffiErrParamIndex(idx)
        Int p = 0
        while p < n {
            if p > 0 {
                args = args + ", "
            }
            String ty = self.ffiParamType(idx, p)
            if p == epi {
                args = args + "&xn_err"
            } else if ty == "String" {
                args = args + "a" + str(p) + "->bytes, a" + str(p) + "->len"
            } else if ty == "Bytes" {
                args = args + "xrt_bytes_data(a" + str(p) + "), xrt_bytes_len(a" + str(p) + ")"
            } else if ty == "Int32" || ty == "Bool" {
                args = args + "(int32_t)a" + str(p)
            } else if ty == "Context" {
                args = args + "(xrt_context *)a" + str(p)
            } else {
                args = args + "a" + str(p)
            }
            p = p + 1
        }
        return args
    }

    String ffiWrapperDef(Int idx) {
        String name = self.ffiCallNames.get(idx)
        String cname = self.ffiCallCNames.get(idx)
        String rt = self.ffiCallRets.get(idx)
        Int epi = self.ffiErrParamIndex(idx)
        String call = cname + "(" + self.ffiWrapperArgs(idx) + ")"
        String body = self.ffiWrapperSig(idx) + " {\n"
        if epi >= 0 {
            body = body + "  int32_t xn_err = 0;\n"
        }
        if rt == "void" || rt == "Void" || rt == "Unit" {
            body = body + "  " + call + ";\n"
        } else {
            String miniRet = self.ffiMiniType(rt)
            String out = call
            if rt == "String" {
                out = "rt_string_from_c((const char *)" + call + ")"
            } else if rt == "Bool" {
                out = "(" + call + ") ? 1 : 0"
            } else if rt != "Double" && rt != "Float" {
                out = "(int64_t)(" + call + ")"
            }
            body = body + "  " + miniRet + " xn_out = " + out + ";\n"
        }
        if epi >= 0 {
            body = body + "  *a" + str(epi) + " = (int64_t)xn_err;\n"
        }
        if rt == "void" || rt == "Void" || rt == "Unit" {
            body = body + "  return;\n"
        } else {
            body = body + "  return xn_out;\n"
        }
        return body + "}"
    }

    Void emitFfiDecls() {
        Int i = 0
        while i < self.ffiCallNames.length() {
            if !self.ffiSpecial(self.ffiCallNames.get(i)) && self.ffiEntryOk(i) && !self.ffiHardProto(self.ffiCallCNames.get(i)) {
                self.emit(self.ffiAbiProto(i))
            }
            i = i + 1
        }
        if self.ffiCallNames.length() > 0 {
            self.emit("")
        }
        i = 0
        while i < self.ffiCallNames.length() {
            if !self.ffiSpecial(self.ffiCallNames.get(i)) && self.ffiEntryOk(i) {
                self.emit(self.ffiWrapperDef(i))
            }
            i = i + 1
        }
        if self.ffiCallNames.length() > 0 {
            self.emit("")
        }
    }

    String closureCast(String ty) {
        String ret = self.ctype(self.fnRetType(ty))
        List<String> ps = self.fnParams(ty)
        String sig = ret + " (*)(void *"
        Int i = 0
        while i < ps.length() {
            sig = sig + ", " + self.ctype(ps.get(i))
            i = i + 1
        }
        return sig + ")"
    }

    String closureCall(String ty, String target, AstNode call) {
        String b = "((" + self.closureCast(ty) + ")" + target + ".fn)(" + target + ".env"
        Int i = 0
        while i < call.kids.length() {
            b = b + ", " + self.expr(call.kids.get(i))
            i = i + 1
        }
        return b + ")"
    }

    String lambdaProto(Int i) {
        AstNode lam = self.lambdas.get(i)
        String ft = self.lambdaTypes.get(i)
        String sig = "static " + self.ctype(self.fnRetType(ft)) + " xn_lambda_" + str(i) + "(void *xn_env"
        Int pi = 0
        while pi < lam.kids.length() {
            AstNode p = lam.kids.get(pi)
            if p.kind == "Param" {
                List<String> pp = p.text.split(" ")
                if pp.length() >= 2 {
                    sig = sig + ", " + self.ctype(pp.get(0)) + " " + pp.get(1)
                }
            }
            pi = pi + 1
        }
        if self.lambdaMode(i) == "task" && !self.lambdaHasParams(lam) {
            sig = sig + ", xrt_context *xn_task_ctx"
        }
        return sig + ");"
    }

    String lockAdapterProto(Int i) {
        return "static int32_t xn_lock_body_" + str(i) + "(void *data, void *env, xrt_context *ctx);"
    }

    String lambdaMode(Int i) {
        if i >= 0 && i < self.lambdaModes.length() {
            return self.lambdaModes.get(i)
        }
        return ""
    }

    String taskAdapterProto(Int i) {
        return "static int32_t xn_task_body_" + str(i) + "(void *env, xrt_context *ctx, xrt_task_result *out);"
    }

    Void emitLockAdapter(Int i) {
        AstNode lam = self.lambdas.get(i)
        String pt = self.lambdaFirstParamType(lam)
        self.emit("static int32_t xn_lock_body_" + str(i) + "(void *data, void *env, xrt_context *ctx) {")
        self.emit("  (void)ctx;")
        self.emit("  xn_closure *xn_cl = (xn_closure *)env;")
        if self.lambdaHasParams(lam) {
            self.emit("  ((void (*)(void *, " + self.ctype(pt) + "))xn_cl->fn)(xn_cl->env, (" + self.ctype(pt) + ")(intptr_t)data);")
        } else {
            self.emit("  ((void (*)(void *))xn_cl->fn)(xn_cl->env);")
        }
        self.emit("  return 0;")
        self.emit("}")
        self.emit("")
    }

    Void emitTaskAdapter(Int i) {
        String rt = self.lambdaTypes.get(i)
        String vt = self.resultValue(self.fnRetType(rt))
        String mapv = "(void *)(intptr_t)(r.i)"
        if vt == "String" {
            mapv = "(void *)(r.s)"
        } else if vt != "Int" && vt != "Int32" && vt != "Int64" && vt != "Long" &&
                  vt != "Bool" && vt != "Char" {
            mapv = "(void *)(r.p)"
        }
        self.emit("static int32_t xn_task_body_" + str(i) + "(void *env, xrt_context *ctx, xrt_task_result *out) {")
        self.emit("  xn_closure *xn_cl = (xn_closure *)env;")
        if self.lambdaHasParams(self.lambdas.get(i)) {
            String pt = self.lambdaFirstParamType(self.lambdas.get(i))
            if pt == "Context" {
                self.emit("  xn_Result r = ((xn_Result (*)(void *, xrt_context *))xn_cl->fn)(xn_cl->env, ctx);")
            } else {
                self.emit("  (void)ctx;")
                self.emit("  xn_Result r = ((xn_Result (*)(void *))xn_cl->fn)(xn_cl->env);")
            }
        } else if self.lambdaMode(i) == "task" {
            self.emit("  xn_Result r = ((xn_Result (*)(void *, xrt_context *))xn_cl->fn)(xn_cl->env, ctx);")
        } else {
            self.emit("  (void)ctx;")
            self.emit("  xn_Result r = ((xn_Result (*)(void *))xn_cl->fn)(xn_cl->env);")
        }
        self.emit("  out->ok = r.ok;")
        self.emit("  out->value = r.ok ? " + mapv + " : NULL;")
        self.emit("  out->kind = r.ok ? (xrt_error_kind)0 : (xrt_error_kind)(intptr_t)r.err;")
        self.emit("  out->error = NULL;")
        self.emit("  return 0;")
        self.emit("}")
        self.emit("")
    }

    Void emitLambdaDef(Int i) {
        AstNode lam = self.lambdas.get(i)
        String ft = self.lambdaTypes.get(i)
        self.emit(self.lambdaProto(i).substring(0, self.lambdaProto(i).length() - 1) + " {")
        self.curRet = self.fnRetType(ft)
        String oldClass = self.curClass
        String oldCtx = self.curCtxExpr
        if self.lambdaMode(i) == "task" && !self.lambdaHasParams(lam) {
            self.curCtxExpr = "xn_task_ctx"
        }
        String owner = self.lambdaOwners.get(i)
        if owner != "" {
            self.curClass = owner
        }
        self.popTo(0)
        List<String> caps = self.splitCaps(self.lambdaCaptures.get(i))
        List<String> capTypes = self.splitCaps(self.lambdaCaptureTypes.get(i))
        if caps.length() > 0 {
            self.emit("  void **xn_caps = (void **)xn_env;")
        }
        Int ci = 0
        while ci < caps.length() {
            String ct = self.ctype(capTypes.get(ci))
            self.emit("  " + ct + " " + caps.get(ci) + " = *(" + ct + " *)xn_caps[" + str(ci) + "];")
            self.addVar(capTypes.get(ci), caps.get(ci))
            ci = ci + 1
        }
        Int pi = 0
        while pi < lam.kids.length() {
            AstNode p = lam.kids.get(pi)
            if p.kind == "Param" {
                List<String> pp = p.text.split(" ")
                if pp.length() >= 2 {
                    self.addVar(pp.get(0), pp.get(1))
                }
            }
            pi = pi + 1
        }
        pi = 0
        while pi < lam.kids.length() {
            if lam.kids.get(pi).kind == "Block" {
                self.blockBody(lam.kids.get(pi), "  ")
            }
            pi = pi + 1
        }
        self.popTo(0)
        self.curClass = oldClass
        self.curCtxExpr = oldCtx
        self.emit("}")
        self.emit("")
    }

    Bool isEnumName(String name) {
        Int i = 0
        while i < self.program.kids.length() {
            AstNode n = self.program.kids.get(i)
            if n.kind == "Enum" && n.text == name {
                return true
            }
            i = i + 1
        }
        return false
    }

    Int enumValue(String name, String item) {
        Int i = 0
        while i < self.program.kids.length() {
            AstNode n = self.program.kids.get(i)
            if n.kind == "Enum" && n.text == name {
                Int j = 0
                while j < n.kids.length() {
                    AstNode it = n.kids.get(j)
                    if it.kind == "EnumItem" && it.text == item {
                        return j
                    }
                    j = j + 1
                }
            }
            i = i + 1
        }
        return 0
    }

    List<String> enumItems(String name) {
        List<String> res = []
        Int i = 0
        while i < self.program.kids.length() {
            AstNode n = self.program.kids.get(i)
            if n.kind == "Enum" && n.text == name {
                Int j = 0
                while j < n.kids.length() {
                    AstNode it = n.kids.get(j)
                    if it.kind == "EnumItem" {
                        res.push(it.text)
                    }
                    j = j + 1
                }
            }
            i = i + 1
        }
        return res
    }

    String enumCaseItem(AstNode n, String enumName) {
        if n.kind != "Member" || n.kids.length() == 0 {
            return ""
        }
        if self.typeOf(n) != enumName {
            return ""
        }
        return n.text
    }

    Bool isClass(String name) {
        Int i = 0
        while i < self.program.kids.length() {
            AstNode n = self.program.kids.get(i)
            if (n.kind == "Class" || n.kind == "Struct") && n.text == name {
                return true
            }
            if n.kind == "Enum" && n.text == name {
                Int j = 0
                while j < n.kids.length() {
                    if n.kids.get(j).kind == "Data" {
                        return true
                    }
                    j = j + 1
                }
            }
            i = i + 1
        }
        return false
    }

    Bool isDataEnum(String name) {
        Int i = 0
        while i < self.program.kids.length() {
            AstNode n = self.program.kids.get(i)
            if n.kind == "Enum" && n.text == name {
                Int j = 0
                while j < n.kids.length() {
                    if n.kids.get(j).kind == "Data" {
                        return true
                    }
                    j = j + 1
                }
            }
            i = i + 1
        }
        return false
    }

    AstNode classNode(String name) {
        Int i = 0
        while i < self.program.kids.length() {
            AstNode n = self.program.kids.get(i)
            if ((n.kind == "Class" || n.kind == "Struct") && n.text == name) ||
               (n.kind == "Enum" && n.text == name && self.isDataEnum(name)) {
                return n
            }
            i = i + 1
        }
        return new AstNode("error", name, 1, 1)
    }

    String fieldType(String cls, String fname) {
        AstNode c = self.classNode(cls)
        Int i = 0
        while i < c.kids.length() {
            AstNode k = c.kids.get(i)
            if k.kind == "Field" {
                List<String> parts = k.text.split(" ")
                if parts.length() >= 2 && parts.get(1) == fname {
                    return parts.get(0)
                }
            }
            i = i + 1
        }
        return "Any"
    }

    Bool isStaticMethod(String cls, String mname) {
        AstNode c = self.classNode(cls)
        Int i = 0
        while i < c.kids.length() {
            AstNode k = c.kids.get(i)
            if k.kind == "Method" && k.text == mname {
                Int j = 0
                while j < k.kids.length() {
                    if k.kids.get(j).kind == "Static" {
                        return true
                    }
                    j = j + 1
                }
            }
            i = i + 1
        }
        return false
    }

    String methodRet(String cls, String mname) {
        AstNode c = self.classNode(cls)
        Int i = 0
        while i < c.kids.length() {
            AstNode k = c.kids.get(i)
            if k.kind == "Method" && k.text == mname {
                String r = self.retNode(k).text
                return r
            }
            i = i + 1
        }
        return "Any"
    }

    Int varIndex(String name) {
        Int i = self.vars.length() - 1
        while i >= 0 {
            if self.vars.get(i) == name {
                return i
            }
            i = i - 1
        }
        return -1
    }

    String findVar(String name) {
        Int i = self.vars.length() - 1
        while i >= 0 {
            if self.vars.get(i) == name {
                return self.varTypes.get(i)
            }
            i = i - 1
        }
        return "Any"
    }

    Void addVar(String ty, String name) {
        self.vars.push(name)
        self.varTypes.push(ty)
    }

    Void popTo(Int mark) {
        while self.vars.length() > mark {
            self.vars.remove(self.vars.length() - 1)
            self.varTypes.remove(self.varTypes.length() - 1)
        }
    }

    String methodType(String bt, String mth, AstNode n) {
        if bt == "AtomicInt" {
            if mth == "load" { return "Int" }
            if mth == "store" { return "Unit" }
            if mth == "cas" || mth == "compareExchange" { return "Bool" }
        }
        if bt == "AtomicBool" {
            if mth == "load" { return "Bool" }
            if mth == "store" { return "Unit" }
            if mth == "cas" || mth == "compareExchange" { return "Bool" }
        }
        if bt.indexOf("AtomicRef<") == 0 {
            if mth == "load" { return bt.substring(10, bt.length() - 11) }
            if mth == "store" { return "Unit" }
            if mth == "cas" || mth == "compareExchange" { return "Bool" }
        }
        if bt.indexOf("Channel<") == 0 {
            String elementType = bt.substring(8, bt.length() - 9)
            if mth == "send" { return "Result<void,CancelledError>" }
            if mth == "receive" { return "Result<" + elementType + ",CancelledError>" }
            if mth == "close" { return "Unit" }
        }
        if bt == "Mutex" || bt.indexOf("Mutex<") == 0 {
            if mth == "withLock" { return "Result<void,TaskError>" }
        }
        if bt == "Context" {
            if mth == "isCancelled" { return "Bool" }
            if mth == "cancel" { return "Unit" }
            if mth == "wait" { return "Unit" }
        }
        if bt == "TaskGroup" {
            if mth == "spawn" {
                String exp = "Result<Int,TaskError>()"
                if n.kids.length() > 1 { exp = self.spawnLambdaType(n.kids.get(1)) }
                return "Task<" + self.resultValue(self.fnRetType(exp)) + ">"
            }
            if mth == "cancel" { return "Unit" }
            if mth == "close" { return "Result<void,TaskError>" }
        }
        if bt == "Task" || bt.indexOf("Task<") == 0 {
            if mth == "join" || mth == "joinDeadline" {
                String et = "Int"
                if bt.indexOf("Task<") == 0 { et = bt.substring(5, bt.length() - 6) }
                return "Result<" + et + ",TaskError>"
            }
        }
        if bt == "String" {
            if mth == "length" || mth == "indexOf" || mth == "indexOfByte" || mth == "get" {
                return "Int"
            }
            if mth == "substring" || mth == "charAt" {
                return "String"
            }
            if mth == "trim" || mth == "replace" || mth == "toUpper" || mth == "toLower" {
                return "String"
            }
            if mth == "startsWith" || mth == "endsWith" {
                return "Bool"
            }
            if mth == "split" {
                return "List<String>"
            }
        }
        if bt == "Bytes" {
            if mth == "fromString" {
                return "Bytes"
            }
            if mth == "alloc" {
                return "Bytes"
            }
            if mth == "empty" {
                return "Bytes"
            }
            if mth == "length" || mth == "get" {
                return "Int"
            }
            if mth == "slice" || mth == "toString" {
                return "Bytes"
            }
            if mth == "set" || mth == "append" || mth == "push" {
                return "Unit"
            }
        }
        if self.isSet(bt) {
            if mth == "length" {
                return "Int"
            }
            if mth == "has" {
                return "Bool"
            }
            if mth == "add" || mth == "remove" {
                return "Bool"
            }
            if mth == "clear" {
                return "Unit"
            }
        }
        if self.isResult(bt) {
            if mth == "isOk" || mth == "isErr" {
                return "Bool"
            }
            if mth == "value" || mth == "unwrapOr" {
                return self.resultValue(bt)
            }
            if mth == "error" {
                return self.resultError(bt)
            }
        }
        if self.isArray(bt) {
            if mth == "length" {
                return "Int"
            }
            if mth == "copy" {
                return "List<" + self.elementType(bt) + ">"
            }
            if mth == "get" {
                return self.elementType(bt)
            }
            if mth == "push" || mth == "remove" || mth == "set" || mth == "insert" || mth == "clear" {
                return "Unit"
            }
            if mth == "join" {
                return "String"
            }
        }
        if self.isMap(bt) {
            if mth == "length" {
                return "Int"
            }
            if mth == "has" {
                return "Bool"
            }
            if mth == "put" || mth == "remove" {
                return "Bool"
            }
            if mth == "clear" {
                return "Unit"
            }
            if mth == "getOr" || mth == "removeOr" {
                return self.mapValue(bt)
            }
            if mth == "tryGet" {
                return "Result<" + self.mapValue(bt) + ",Error>"
            }
            if mth == "keys" {
                return "List<" + self.mapKey(bt) + ">"
            }
            if mth == "values" {
                return "List<" + self.mapValue(bt) + ">"
            }
            if mth == "entries" {
                if bt == "Map<Int,Int>" {
                    return "List<IntPair>"
                }
                return "List<Pair>"
            }
        }
        if self.isProtocol(bt) {
            return self.protoRet(bt, mth)
        }
        return self.methodRet(bt, mth)
    }

    String mapMethodExpr(String bv, String bt, String mth, AstNode n, Int off, Bool useOff) {
        Int base = 0
        if useOff {
            base = off
        }
        Int argc = n.kids.length() - base
        Bool genericMap = self.isGenericMap(bt)
        String keyTy = self.mapKey(bt)
        String valTy = self.mapValue(bt)
        if genericMap {
            if self.kindOf(keyTy) == "-1" || self.kindOf(valTy) == "-1" {
                self.fail("generic Map does not support key/value type: " + bt)
                return "0"
            }
            self.registerGenericMap(bt)
        }
        String mapPrefix = ""
        if bt == "Map<String,Int>" {
            mapPrefix = "xn_map_s_i_"
        } else if bt == "Map<Int,Int>" {
            mapPrefix = "xn_map_i_i_"
        }
        if mth == "length" {
            return "((int64_t)" + bv + "->len)"
        }
        if mth == "has" && argc >= 1 {
            String key = self.expr(n.kids.get(base))
            if genericMap {
                return "xn_map_g_has(" + bv + ", " + self.encodeOf(keyTy, key) + ")"
            }
            return mapPrefix + "has(" + bv + ", " + key + ")"
        }
        if mth == "put" && argc >= 2 {
            String key = self.expr(n.kids.get(base))
            String val = self.expr(n.kids.get(base + 1))
            if genericMap {
                return "xn_map_g_put_replaced(" + bv + ", " + self.encodeOf(keyTy, key) + ", " + self.encodeOf(valTy, val) + ")"
            }
            return mapPrefix + "put_replaced(" + bv + ", " + key + ", " + val + ")"
        }
        if mth == "getOr" && argc >= 2 {
            String key = self.expr(n.kids.get(base))
            String fallback = self.expr(n.kids.get(base + 1))
            if genericMap {
                return self.decodeOf(valTy, "xn_map_g_getOr(" + bv + ", " + self.encodeOf(keyTy, key) + ", " + self.encodeOf(valTy, fallback) + ")")
            }
            return mapPrefix + "getOr(" + bv + ", " + key + ", " + fallback + ")"
        }
        if mth == "remove" && argc >= 1 {
            String key = self.expr(n.kids.get(base))
            if genericMap {
                return "xn_map_g_remove(" + bv + ", " + self.encodeOf(keyTy, key) + ")"
            }
            return mapPrefix + "remove(" + bv + ", " + key + ")"
        }
        if mth == "removeOr" && argc >= 2 {
            String key = self.expr(n.kids.get(base))
            String fallback = self.expr(n.kids.get(base + 1))
            if genericMap {
                return self.decodeOf(valTy, "xn_map_g_remove_value(" + bv + ", " + self.encodeOf(keyTy, key) + ", " + self.encodeOf(valTy, fallback) + ")")
            }
            return mapPrefix + "remove_value(" + bv + ", " + key + ", " + fallback + ")"
        }
        if mth == "tryGet" && argc >= 1 {
            String key = self.expr(n.kids.get(base))
            String err = "(xn_Result){ .ok = 0, .err = (void *)xn_builtin_error_new(1, \"tryGet: key not found\") }"
            if genericMap {
                String stored = "xn_map_g_getOr(" + bv + ", " + self.encodeOf(keyTy, key) + ", " + self.encodeOf(valTy, "0") + ")"
                String ok = "(xn_Result){ .ok = 1, " + self.resultInitField("Result<" + valTy + ",Error>", self.decodeOf(valTy, stored)) + " }"
                return "(xn_map_g_has(" + bv + ", " + self.encodeOf(keyTy, key) + ") ? " + ok + " : " + err + ")"
            }
            String ok = "(xn_Result){ .ok = 1, " + self.resultInitField("Result<" + valTy + ",Error>", mapPrefix + "getOr(" + bv + ", " + key + ", 0)") + " }"
            return "(" + mapPrefix + "has(" + bv + ", " + key + ") ? " + ok + " : " + err + ")"
        }
        if mth == "keys" {
            if genericMap {
                return self.genericMapKeysName(bt) + "(" + bv + ")"
            }
            return mapPrefix + "keys(" + bv + ")"
        }
        if mth == "values" {
            if genericMap {
                return self.genericMapValuesName(bt) + "(" + bv + ")"
            }
            return mapPrefix + "values(" + bv + ")"
        }
        if mth == "entries" {
            if bt == "Map<String,Int>" {
                return "xn_map_s_i_entries(" + bv + ")"
            }
            if bt == "Map<Int,Int>" {
                return "xn_map_i_i_entries(" + bv + ")"
            }
            return self.genericMapEntriesName(bt) + "(" + bv + ")"
        }
        if mth == "clear" {
            return "(" + bv + "->len = 0)"
        }
        return "0"
    }

    String setMethodExpr(String bv, String bt, String mth, AstNode n, Int off, Bool useOff) {
        Int base = 0
        if useOff {
            base = off
        }
        Int argc = n.kids.length() - base
        Bool genericSet = self.isGenericSet(bt)
        String elemTy = self.setElementOf(bt)
        if genericSet {
            if self.kindOf(elemTy) == "-1" {
                self.fail("generic Set does not support element type: " + bt)
                return "0"
            }
            self.registerGenericSet(bt)
        }
        String setPrefix = ""
        if bt == "Set<Int>" {
            setPrefix = "xn_set_i_"
        } else if bt == "Set<String>" {
            setPrefix = "xn_set_s_"
        }
        if mth == "length" {
            return "((int64_t)" + bv + "->len)"
        }
        if mth == "has" && argc >= 1 {
            String v = self.expr(n.kids.get(base))
            if genericSet {
                return "xn_set_g_has(" + bv + ", " + self.encodeOf(elemTy, v) + ")"
            }
            return setPrefix + "has(" + bv + ", " + v + ")"
        }
        if mth == "add" && argc >= 1 {
            String v = self.expr(n.kids.get(base))
            if genericSet {
                return "xn_set_g_add(" + bv + ", " + self.encodeOf(elemTy, v) + ")"
            }
            return setPrefix + "add(" + bv + ", " + v + ")"
        }
        if mth == "remove" && argc >= 1 {
            String v = self.expr(n.kids.get(base))
            if genericSet {
                return "xn_set_g_remove(" + bv + ", " + self.encodeOf(elemTy, v) + ")"
            }
            return setPrefix + "remove(" + bv + ", " + v + ")"
        }
        if mth == "clear" {
            return "(" + bv + "->len = 0)"
        }
        return "0"
    }

    String methodExpr(String bv, String bt, String mth, AstNode n, Int off) {
        if bt == "AtomicInt" {
            if mth == "load" { return "xrt_atomic_int_load(" + bv + ")" }
            if mth == "store" {
                return "xrt_atomic_int_store(" + bv + ", " + self.expr(n.kids.get(off)) + ")"
            }
            if mth == "cas" || mth == "compareExchange" {
                return "((xrt_atomic_int_cas(" + bv + ", " + self.expr(n.kids.get(off)) + ", " + self.expr(n.kids.get(off + 1)) + ") != 0) ? 1 : 0)"
            }
        }
        if bt == "AtomicBool" {
            if mth == "load" { return "xrt_atomic_bool_load(" + bv + ")" }
            if mth == "store" {
                return "xrt_atomic_bool_store(" + bv + ", " + self.expr(n.kids.get(off)) + ")"
            }
            if mth == "cas" || mth == "compareExchange" {
                return "((xrt_atomic_bool_cas(" + bv + ", " + self.expr(n.kids.get(off)) + ", " + self.expr(n.kids.get(off + 1)) + ") != 0) ? 1 : 0)"
            }
        }
        if bt.indexOf("AtomicRef<") == 0 {
            if mth == "load" { return "((rt_string *)xrt_atomic_ref_load(" + bv + "))" }
            if mth == "store" {
                return "xrt_atomic_ref_store(" + bv + ", (void *)(" + self.expr(n.kids.get(off)) + "))"
            }
            if mth == "cas" || mth == "compareExchange" {
                return "((xrt_atomic_ref_cas(" + bv + ", (void *)(" + self.expr(n.kids.get(off)) + "), (void *)(" + self.expr(n.kids.get(off + 1)) + ")) != 0) ? 1 : 0)"
            }
        }
        if bt.indexOf("Channel<") == 0 {
            String elementType = bt.substring(8, bt.length() - 9)
            if mth == "send" {
                if elementType == "Int" { return "xn_channel_send_int(" + bv + ", " + self.expr(n.kids.get(off)) + ", " + self.curCtxExpr + ")" }
                if elementType == "Double" { return "xn_channel_send_double(" + bv + ", " + self.expr(n.kids.get(off)) + ", " + self.curCtxExpr + ")" }
                if elementType == "Int128" { return "xn_channel_send_int128(" + bv + ", " + self.expr(n.kids.get(off)) + ", " + self.curCtxExpr + ")" }
                if elementType == "Result<Int,String>" { return "xn_channel_send_result_is(" + bv + ", " + self.expr(n.kids.get(off)) + ", " + self.curCtxExpr + ")" }
                if self.isResult(elementType) { return "xn_channel_send_result(" + bv + ", " + self.expr(n.kids.get(off)) + ", " + self.curCtxExpr + ")" }
                return "xn_channel_send_ptr(" + bv + ", (void *)(" + self.expr(n.kids.get(off)) + "), " + self.curCtxExpr + ")"
            }
            if mth == "receive" {
                if elementType == "Int" { return "xn_channel_recv_int(" + bv + ", " + self.curCtxExpr + ")" }
                if elementType == "Double" { return "xn_channel_recv_double(" + bv + ", " + self.curCtxExpr + ")" }
                if elementType == "Int128" { return "xn_channel_recv_int128(" + bv + ", " + self.curCtxExpr + ")" }
                if elementType == "Result<Int,String>" { return "xn_channel_recv_result_is(" + bv + ", " + self.curCtxExpr + ")" }
                if self.isResult(elementType) { return "xn_channel_recv_result(" + bv + ", " + self.curCtxExpr + ")" }
                return "xn_channel_recv_ptr(" + bv + ", " + self.curCtxExpr + ")"
            }
            if mth == "close" { return "xrt_channel_close(" + bv + ")" }
        }
        if bt == "Mutex" || bt.indexOf("Mutex<") == 0 {
            if mth == "withLock" && n.kids.length() > off {
                AstNode lam = n.kids.get(off)
                Int li = self.lambdaIndex(lam)
                return "xn_mutex_lock(" + bv + ", " + self.expr(lam) + ", xn_lock_body_" + str(li) + ")"
            }
        }
        if bt == "Context" {
            if mth == "isCancelled" { return "xrt_context_cancelled(" + bv + ")" }
            if mth == "cancel" { return "xrt_context_cancel(" + bv + ")" }
            if mth == "wait" { return "xrt_context_wait(" + bv + ")" }
        }
        if bt == "TaskGroup" {
            if mth == "spawn" && n.kids.length() > off {
                AstNode lam = n.kids.get(off)
                Int li = self.lambdaIndex(lam)
                return "xn_task_spawn(" + bv + ", " + self.expr(lam) + ", xn_task_body_" + str(li) + ")"
            }
            if mth == "cancel" { return "xrt_task_group_cancel(" + bv + ")" }
            if mth == "close" { return "xn_task_group_close(" + bv + ")" }
        }
        if bt == "Task" || bt.indexOf("Task<") == 0 {
            if mth == "join" { return "xn_task_join(" + bv + ")" }
            if mth == "joinDeadline" {
                String dl = "0"
                if n.kids.length() > off { dl = self.expr(n.kids.get(off)) }
                return "xn_task_join_deadline(" + bv + ", " + dl + ")"
            }
        }
        if bt == "Bytes" {
            if mth == "length" {
                return "((int64_t)xrt_bytes_len(" + bv + "))"
            }
            if mth == "get" {
                return "((int64_t)xrt_bytes_get(" + bv + ", " + self.expr(n.kids.get(off)) + "))"
            }
            if mth == "slice" {
                return "xrt_bytes_slice(" + bv + ", " + self.expr(n.kids.get(off)) + ", " + self.expr(n.kids.get(off + 1)) + ")"
            }
            if mth == "set" {
                return "xrt_bytes_set(" + bv + ", " + self.expr(n.kids.get(off)) + ", " + self.expr(n.kids.get(off + 1)) + ")"
            }
            if mth == "append" {
                return "xrt_bytes_append(" + bv + ", " + self.expr(n.kids.get(off)) + ")"
            }
            if mth == "push" {
                return "xrt_bytes_push(" + bv + ", " + self.expr(n.kids.get(off)) + ")"
            }
            if mth == "toString" {
                return "xn_bytes_to_string(" + bv + ")"
            }
        }
        if bt == "String" {
            if mth == "length" {
                return "((int64_t)" + bv + "->len)"
            }
            if mth == "get" {
                if n.kids.length() > off {
                    return "((int64_t)(unsigned char)" + bv + "->bytes[" + self.expr(n.kids.get(off)) + "])"
                }
                return "0"
            }
            if mth == "indexOf" || mth == "indexOfByte" {
                if n.kids.length() > off {
                    return "xn_str_indexof(" + bv + ", " + self.expr(n.kids.get(off)) + ")"
                }
                return "-1"
            }
            if mth == "substring" {
                if n.kids.length() > off + 1 {
                    return "xn_str_substr(" + bv + ", " + self.expr(n.kids.get(off)) + ", " + self.expr(n.kids.get(off + 1)) + ")"
                }
                return "rt_string_from_c(\"\")"
            }
            if mth == "charAt" {
                if n.kids.length() > off {
                    return "xn_str_substr(" + bv + ", " + self.expr(n.kids.get(off)) + ", 1)"
                }
                return "rt_string_from_c(\"\")"
            }
            if mth == "trim" {
                return "xn_str_trim(" + bv + ")"
            }
            if mth == "toUpper" || mth == "toLower" {
                String up = "0"
                if mth == "toUpper" {
                    up = "1"
                }
                return "xn_str_case(" + bv + ", " + up + ")"
            }
            if mth == "replace" && n.kids.length() > off + 1 {
                return "xn_str_replace(" + bv + ", " + self.expr(n.kids.get(off)) + ", " + self.expr(n.kids.get(off + 1)) + ")"
            }
            if mth == "startsWith" {
                if n.kids.length() > off {
                    return "xn_str_startswith(" + bv + ", " + self.expr(n.kids.get(off)) + ")"
                }
                return "0"
            }
            if mth == "endsWith" {
                if n.kids.length() > off {
                    return "xn_str_endswith(" + bv + ", " + self.expr(n.kids.get(off)) + ")"
                }
                return "0"
            }
            if mth == "split" {
                if n.kids.length() > off {
                    return "xn_str_split(" + bv + ", " + self.expr(n.kids.get(off)) + ")"
                }
                return "xn_arr_s_new(4)"
            }
        }
        if self.isSet(bt) {
            return self.setMethodExpr(bv, bt, mth, n, off, true)
        }
        if self.isResult(bt) {
            if mth == "isOk" {
                return "((" + bv + ").ok != 0)"
            }
            if mth == "isErr" {
                return "((" + bv + ").ok == 0)"
            }
            if mth == "value" {
                if self.isGenericResult(bt) {
                    return self.resultValueCExpr(bt, bv)
                }
                return "((" + bv + ").value)"
            }
            if mth == "error" {
                if self.isGenericResult(bt) {
                    return "((" + bv + ").err)"
                }
                return "((" + bv + ").error)"
            }
            if mth == "unwrapOr" {
                String d = "0"
                if n.kids.length() > off {
                    d = self.expr(n.kids.get(off))
                }
                if self.isGenericResult(bt) {
                    return "((" + bv + ").ok ? " + self.resultValueExpr(bt, bv) + " : " + d + ")"
                }
                return "((" + bv + ").ok ? (" + bv + ").value : " + d + ")"
            }
        }
        if self.isArray(bt) {
            if mth == "length" {
                return "((int64_t)" + bv + "->len)"
            }
            if mth == "copy" {
                return self.arrayCName(bt) + "_copy(" + bv + ")"
            }
            if mth == "get" {
                if n.kids.length() > off {
                    return self.arrayGet(bt, bv, self.expr(n.kids.get(off)))
                }
                return "0"
            }
            if mth == "push" {
                if n.kids.length() > off {
                    return self.arrayPush(bt, bv, self.expr(n.kids.get(off)))
                }
                return "0"
            }
            if mth == "set" {
                if n.kids.length() > off + 1 {
                    return self.arrayCName(bt) + "_set(" + bv + ", " + self.expr(n.kids.get(off)) + ", " + self.expr(n.kids.get(off + 1)) + ")"
                }
                return "0"
            }
            if mth == "insert" {
                if n.kids.length() > off + 1 {
                    return self.arrayCName(bt) + "_insert(" + bv + ", " + self.expr(n.kids.get(off)) + ", " + self.expr(n.kids.get(off + 1)) + ")"
                }
                return "0"
            }
            if mth == "remove" {
                if n.kids.length() > off {
                    return self.arrayCName(bt) + "_remove(" + bv + ", " + self.expr(n.kids.get(off)) + ")"
                }
                return "0"
            }
            if mth == "join" {
                if n.kids.length() > off {
                    return "xn_arr_s_join(" + bv + ", " + self.expr(n.kids.get(off)) + ")"
                }
                return "rt_string_from_c(\"\")"
            }
            if mth == "clear" {
                return "(" + bv + "->len = 0)"
            }
            if mth == "tryGet" && n.kids.length() > off {
                String index = self.expr(n.kids.get(off))
                String resultTy = "Result<" + self.elementType(bt) + ",Error>"
                String ok = "(xn_Result){ .ok = 1, " + self.resultInitField(resultTy, self.arrayGet(bt, bv, index)) + " }"
                String err = "(xn_Result){ .ok = 0, .err = (void *)xn_builtin_error_new(0, \"tryGet: index out of range\") }"
                return "((" + index + " >= 0 && " + index + " < (int64_t)" + bv + "->len) ? " + ok + " : " + err + ")"
            }
            if mth == "tryRemove" && n.kids.length() > off {
                String index = self.expr(n.kids.get(off))
                return self.arrayCName(bt) + "_try_remove(" + bv + ", " + index + ")"
            }
            if (mth == "trySet" || mth == "tryInsert") && n.kids.length() > off + 1 {
                String index = self.expr(n.kids.get(off))
                String value = self.expr(n.kids.get(off + 1))
                String call = ""
                if mth == "trySet" {
                    call = self.arrayCName(bt) + "_set(" + bv + ", " + index + ", " + value + ")"
                } else {
                    call = self.arrayCName(bt) + "_insert(" + bv + ", " + index + ", " + value + ")"
                }
                String bound = " < "
                if mth == "tryInsert" { bound = " <= " }
                String err = "(xn_Result){ .ok = 0, .err = (void *)xn_builtin_error_new(0, \"" + mth + ": index out of range\") }"
                return "((" + index + " >= 0 && " + index + bound + "(int64_t)" + bv + "->len) ? (" + call + ", (xn_Result){ .ok = 1 }) : " + err + ")"
            }
        }
        if self.isMap(bt) {
            return self.mapMethodExpr(bv, bt, mth, n, off, true)
        }
        if self.isProtocol(bt) {
            String pb = "xn_proto_" + bt + "_" + mth + "(" + bv
            Int pi = off
            while pi < n.kids.length() {
                pb = pb + ", " + self.expr(n.kids.get(pi))
                pi = pi + 1
            }
            return pb + ")"
        }
        String b = "xn_Cls_" + bt + "_" + mth + "(" + bv
        Int i = off
        while i < n.kids.length() {
            b = b + ", " + self.expr(n.kids.get(i))
            i = i + 1
        }
        return b + ")"
    }

    String fnRet(String name) {
        Int i = 0
        while i < self.program.kids.length() {
            AstNode n = self.program.kids.get(i)
            if n.kind == "Func" && n.text == name {
                return self.retNode(n).text
            }
            i = i + 1
        }
        return "Any"
    }

    String typeOf(AstNode n) {
        if n.kind == "Int" {
            return "Int"
        }
        if n.kind == "Long" {
            return "Long"
        }
        if n.kind == "Double" {
            return "Double"
        }
        if n.kind == "String" {
            return "String"
        }
        if n.kind == "Null" {
            return "Null"
        }
        if n.kind == "Bool" {
            return "Bool"
        }
        if n.kind == "Char" {
            return "Char"
        }
        if n.kind == "Lambda" {
            Int li = self.lambdaIndex(n)
            if li >= 0 {
                return self.lambdaTypes.get(li)
            }
            return "Any"
        }
        if n.kind == "Ternary" {
            if n.kids.length() < 3 {
                return "Any"
            }
            return self.typeOf(n.kids.get(1))
        }
        if n.kind == "Cast" {
            return n.text
        }
        if n.kind == "Is" {
            return "Bool"
        }
        if n.kind == "Unary" {
            if n.kids.length() == 0 {
                return "Any"
            }
            if n.text == "!" {
                return "Bool"
            }
            return self.typeOf(n.kids.get(0))
        }
        if n.kind == "ArrayLit" {
            if n.kids.length() == 0 {
                return "Int[]"
            }
            return self.typeOf(n.kids.get(0)) + "[]"
        }
        if n.kind == "MapLit" {
            if n.kids.length() >= 2 {
                return "Map<" + self.typeOf(n.kids.get(0)) + "," + self.typeOf(n.kids.get(1)) + ">"
            }
            return "Map<String,Int>"
        }
        if n.kind == "Index" {
            if n.kids.length() < 2 {
                return "Any"
            }
            return self.elementType(self.typeOf(n.kids.get(0)))
        }
        if n.kind == "Name" {
            if self.isEnumName(n.text) {
                return n.text
            }
            if n.text == "self" && self.curClass != "" {
                return self.curClass
            }
            String vt = self.findVar(n.text)
            if vt != "Any" {
                return vt
            }
            String ft = self.curFieldType(n.text)
            if ft != "Any" {
                return ft
            }
            return self.topFieldType(n.text)
        }
        if n.kind == "New" {
            return n.text
        }
        if n.kind == "Binary" {
            if n.text == "==" || n.text == "!=" || n.text == "<" ||
                n.text == "<=" || n.text == ">" || n.text == ">=" ||
                n.text == "&&" || n.text == "||" {
                return "Bool"
            }
            if n.text == "+" && self.typeOf(n.kids.get(0)) == "String" {
                return "String"
            }
            if self.typeOf(n.kids.get(0)) == "Double" || self.typeOf(n.kids.get(1)) == "Double" ||
               self.typeOf(n.kids.get(0)) == "Float" || self.typeOf(n.kids.get(1)) == "Float" {
                return "Double"
            }
            String leftType = self.typeOf(n.kids.get(0))
            String rightType = self.typeOf(n.kids.get(1))
            if leftType == "Int128" || rightType == "Int128" {
                return "Int128"
            }
            if leftType == "Long" || leftType == "Int64" || leftType == "Int32" ||
               rightType == "Long" || rightType == "Int64" || rightType == "Int32" {
                return "Long"
            }
            return "Int"
        }
        if n.kind == "Try" {
            if n.kids.length() == 0 {
                return "Any"
            }
            return self.resultValue(self.typeOf(n.kids.get(0)))
        }
        if n.kind == "MethodCall" {
            if n.kids.length() < 1 {
                return "Any"
            }
            return self.methodType(self.typeOf(n.kids.get(0)), n.text, n)
        }
        if n.kind == "Call" {
            if n.text == "super.deinit" {
                return "Unit"
            }
            if n.text == "xdkAnnotationRegistry" {
                return "AnnotationRegistry"
            }
            if n.text == "xdkAnnotationRegistryVersion" {
                return "Int"
            }
            if n.text == "readFile" || n.text == "listFiles" {
                return "String"
            }
            if n.text == "diagnoseRaw" || n.text == "exitRaw" || n.text == "resourceExistsRaw" || n.text == "resourceCountRaw" || n.text == "fileExistsRaw" {
                return "Int"
            }
            if n.text == "nowMonoRaw" || n.text == "nowWallRaw" {
                return "Long"
            }
            if n.text == "readResourceTextRaw" || n.text == "platformRaw" || n.text == "str" {
                return "String"
            }
            if n.text == "Set.of" {
                if n.kids.length() == 0 {
                    return "Set<Int>"
                }
                AstNode firstSetArg = n.kids.get(0)
                String setElem = self.typeOf(firstSetArg)
                if firstSetArg.kind == "Int" && !self.intLiteralFits32(firstSetArg.text) {
                    setElem = "Long"
                }
                if firstSetArg.kind == "Unary" && firstSetArg.kids.length() > 0 && firstSetArg.kids.get(0).kind == "Int" && !self.intLiteralFits32(firstSetArg.kids.get(0).text) {
                    setElem = "Long"
                }
                return "Set<" + setElem + ">"
            }
            if n.text == "Mutex" {
                if n.kids.length() > 0 {
                    return "Mutex<" + self.typeOf(n.kids.get(0)) + ">"
                }
                return "Mutex<Int>"
            }
            if n.text == "Context.background" {
                return "Context"
            }
            if n.text == "Context.withCancel" || n.text == "Context.withDeadline" || n.text == "Context.withTimeout" {
                return "Context"
            }
            if n.text == "TaskGroup.create" {
                return "TaskGroup"
            }
            if ffiIndex(n.text) >= 0 {
                return ffiRet(n.text)
            }
            if n.text == "Ok" || n.text == "Err" {
                return self.curRet
            }
            if n.text == "print" {
                return "Unit"
            }
            Int fvi = self.varIndex(n.text)
            if fvi >= 0 && self.isFunctionType(self.varTypes.get(fvi)) {
                return self.fnRetType(self.varTypes.get(fvi))
            }
            Int dot = lastDot(n.text)
            if dot >= 0 {
                String base = n.text.substring(0, dot)
                String mth = n.text.substring(dot + 1, n.text.length() - dot - 1)
                String bt = self.pathType(base)
                if bt == "AtomicInt" {
                    if mth == "load" { return "Int" }
                    if mth == "store" { return "Unit" }
                    if mth == "cas" || mth == "compareExchange" { return "Bool" }
                }
                if bt == "AtomicBool" {
                    if mth == "load" { return "Bool" }
                    if mth == "store" { return "Unit" }
                    if mth == "cas" || mth == "compareExchange" { return "Bool" }
                }
                if bt.indexOf("AtomicRef<") == 0 {
                    if mth == "load" { return bt.substring(10, bt.length() - 11) }
                    if mth == "store" { return "Unit" }
                    if mth == "cas" || mth == "compareExchange" { return "Bool" }
                }
                if bt.indexOf("Channel<") == 0 {
                    String elementType = bt.substring(8, bt.length() - 9)
                    if mth == "send" { return "Result<void,CancelledError>" }
                    if mth == "receive" { return "Result<" + elementType + ",CancelledError>" }
                    if mth == "close" { return "Unit" }
                }
                if bt == "Mutex" || bt.indexOf("Mutex<") == 0 {
                    if mth == "withLock" { return "Result<void,TaskError>" }
                }
                if bt == "Context" {
                    if mth == "isCancelled" { return "Bool" }
                    if mth == "cancel" { return "Unit" }
                    if mth == "wait" { return "Unit" }
                }
                if bt == "TaskGroup" {
                    if mth == "spawn" {
                        String exp = "Result<Int,TaskError>()"
                        if n.kids.length() > 0 { exp = self.spawnLambdaType(n.kids.get(0)) }
                        return "Task<" + self.resultValue(self.fnRetType(exp)) + ">"
                    }
                    if mth == "cancel" { return "Unit" }
                    if mth == "close" { return "Result<void,TaskError>" }
                }
                if bt == "Task" || bt.indexOf("Task<") == 0 {
                    if mth == "join" || mth == "joinDeadline" {
                        String et = "Int"
                        if bt.indexOf("Task<") == 0 { et = bt.substring(5, bt.length() - 6) }
                        return "Result<" + et + ",TaskError>"
                    }
                }
                if bt == "Bytes" {
                    if mth == "fromString" {
                        return "Bytes"
                    }
                    if mth == "alloc" {
                        return "Bytes"
                    }
                    if mth == "empty" {
                        return "Bytes"
                    }
                    if mth == "length" || mth == "get" {
                        return "Int"
                    }
                    if mth == "slice" || mth == "toString" {
                        return "Bytes"
                    }
                    if mth == "set" || mth == "append" || mth == "push" {
                        return "Unit"
                    }
                }
                if bt == "String" {
                    if mth == "length" || mth == "indexOf" || mth == "indexOfByte" || mth == "get" {
                        return "Int"
                    }
                    if mth == "substring" || mth == "charAt" {
                        return "String"
                    }
                    if mth == "trim" || mth == "replace" || mth == "toUpper" || mth == "toLower" {
                        return "String"
                    }
                    if mth == "startsWith" || mth == "endsWith" {
                        return "Bool"
                    }
                    if mth == "split" {
                        return "List<String>"
                    }
                }
                if self.isSet(bt) {
                    if mth == "length" {
                        return "Int"
                    }
                    if mth == "has" {
                        return "Bool"
                    }
                    if mth == "add" || mth == "remove" {
                        return "Bool"
                    }
                    if mth == "clear" {
                        return "Unit"
                    }
                }
                if self.isResult(bt) {
                    if mth == "isOk" || mth == "isErr" {
                        return "Bool"
                    }
                    if mth == "value" || mth == "unwrapOr" {
                        return self.resultValue(bt)
                    }
                    if mth == "error" {
                        return self.resultError(bt)
                    }
                }
                if self.isArray(bt) {
                    if mth == "length" {
                        return "Int"
                    }
                    if mth == "copy" {
                        return "List<" + self.elementType(bt) + ">"
                    }
                    if mth == "get" {
                        return self.elementType(bt)
                    }
                    if mth == "push" || mth == "remove" || mth == "clear" {
                        return "Unit"
                    }
                    if mth == "tryGet" || mth == "tryRemove" {
                        return "Result<" + self.elementType(bt) + ",Error>"
                    }
                    if mth == "trySet" || mth == "tryInsert" {
                        return "Result<Unit,Error>"
                    }
                    if mth == "join" {
                        return "String"
                    }
                }
                if self.isMap(bt) {
                    if mth == "length" {
                        return "Int"
                    }
                    if mth == "has" {
                        return "Bool"
                    }
                    if mth == "clear" {
                        return "Unit"
                    }
                    if mth == "put" || mth == "remove" {
                        return "Bool"
                    }
                    if mth == "clear" {
                        return "Unit"
                    }
                    if mth == "getOr" || mth == "removeOr" {
                        return self.mapValue(bt)
                    }
                    if mth == "tryGet" {
                        return "Result<" + self.mapValue(bt) + ",Error>"
                    }
                    if mth == "keys" {
                        return "List<" + self.mapKey(bt) + ">"
                    }
                    if mth == "values" {
                        return "List<" + self.mapValue(bt) + ">"
                    }
                    if mth == "entries" {
                        if bt == "Map<String,Int>" {
                            return "List<Pair>"
                        }
                        if bt == "Map<Int,Int>" {
                            return "List<IntPair>"
                        }
                        return "List<" + self.entryClassName(self.mapKey(bt), self.mapValue(bt)) + ">"
                    }
                }
                if self.isProtocol(bt) {
                    return self.protoRet(bt, mth)
                }
                if self.isClass(bt) {
                    String fty = self.fieldType(bt, mth)
                    if self.isFunctionType(fty) {
                        return self.fnRetType(fty)
                    }
                }
                String mr = self.methodRet(bt, mth)
                if mr != "Any" {
                    return mr
                }
            }
            String fr = self.fnRet(n.text)
            if fr != "Any" {
                return fr
            }
            return "Any"
        }
        if n.kind == "Member" {
            if n.kids.length() == 0 {
                return "Any"
            }
            String bt = self.typeOf(n.kids.get(0))
            if self.isClass(bt) {
                String ft = self.fieldType(bt, n.text)
                if ft != "Any" {
                    return ft
                }
            }
            return "Any"
        }
        return "Any"
    }

    Bool intLiteralFits64(String text) {
        if text.length() < 19 { return true }
        if text.length() > 19 { return false }
        return text <= "9223372036854775807"
    }

    Bool intLiteralFits32(String text) {
        if text.length() < 10 { return true }
        if text.length() > 10 { return false }
        return text <= "2147483647"
    }

    // 仅当字面量里真的有 \0（规范化后为 \000）时才用长度构造，
    // 其余保持 rt_string_from_c，避免 self-host 生成物大面积变化。
    Bool literalHasNul(String text) {
        return text.indexOf("\\000") >= 0
    }

    // 只有非 ASCII / 非简单转义的 Char 字面量需要 U''；ASCII 保持原样，
    // 避免 self-host 生成物出现无意义的大面积变化。
    Bool charNeedsU(String text) {
        if text.length() < 2 {
            return false
        }
        String content = text.substring(1, text.length() - 2)
        if content.length() <= 1 {
            return false
        }
        if content == "\\n" || content == "\\r" || content == "\\t" || content == "\\0" ||
           content == "\\\\" || content == "\\'" || content == "\\\"" {
            return false
        }
        return true
    }

    String expr(AstNode n) {
        if n.kind == "Int" {
            if !self.intLiteralFits64(n.text) {
                return "xn_int128_from_dec(\"" + n.text + "\")"
            }
            return n.text
        }
        if n.kind == "Long" {
            return n.text
        }
        if n.kind == "Double" {
            return n.text
        }
        if n.kind == "String" {
            // 只有内嵌 NUL 需要长度构造；其余仍用 rt_string_from_c，
            // 避免 self-host 生成物大面积变化。sizeof 是编译期常量。
            if self.literalHasNul(n.text) {
                return "rt_string_new(" + n.text + ", sizeof(" + n.text + ") - 1)"
            }
            return "rt_string_from_c(" + n.text + ")"
        }
        if n.kind == "Null" {
            return "0"
        }
        if n.kind == "Bool" {
            if n.text == "true" {
                return "1"
            }
            return "0"
        }
        if n.kind == "Char" {
            // Mini Char 是 32 位；C 的普通字符字面量可能是 8 位。
            // 只有非 ASCII / 非简单转义才用 U''（char32_t）再收窄。
            if self.charNeedsU(n.text) {
                return "((int32_t)U" + n.text + ")"
            }
            return n.text
        }
        if n.kind == "Lambda" {
            Int li = self.lambdaIndex(n)
            if li < 0 {
                self.fail("lambda is missing a function type context")
                return "((xn_closure){0, 0})"
            }
            self.ensureLambdaCaptures(li, n)
            if self.lambdaOwners.get(li) == "" && self.curClass != "" {
                self.lambdaOwners.set(li, self.curClass)
            }
            List<String> caps = self.splitCaps(self.lambdaCaptures.get(li))
            List<String> capTypes = self.splitCaps(self.lambdaCaptureTypes.get(li))
            String selfTy = self.findVar("self")
            if self.curClass != "" && selfTy != "Any" && !self.listHas(caps, "self") {
                caps.push("self")
                capTypes.push(selfTy)
                self.lambdaCaptures.set(li, self.joinCaps(caps))
                self.lambdaCaptureTypes.set(li, self.joinCaps(capTypes))
            }
            if caps.length() == 0 {
                return "((xn_closure){0, (void*)" + self.lambdaName(n) + "})"
            }
            String env = self.temp()
            String cl = self.temp()
            String b = "(({ void **" + env + " = (void **)malloc(sizeof(void *) * " + str(caps.length()) + "); "
            Int ci = 0
            while ci < caps.length() {
                String box = self.temp()
                String ct = self.ctype(capTypes.get(ci))
                b = b + "{ " + ct + " *" + box + " = (" + ct + " *)malloc(sizeof(" + ct + ")); *" + box + " = " + caps.get(ci) + "; " + env + "[" + str(ci) + "] = " + box + "; } "
                if self.isGcRefType(capTypes.get(ci)) {
                    b = b + "rt_gc_root_add((void *)" + caps.get(ci) + "); "
                }
                ci = ci + 1
            }
            b = b + "xn_closure " + cl + " = { (void *)" + env + ", (void *)" + self.lambdaName(n) + " }; " + cl + "; }))"
            return b
        }
        if n.kind == "Ternary" {
            if n.kids.length() < 3 {
                return "0"
            }
            return "((" + self.expr(n.kids.get(0)) + ") ? (" + self.expr(n.kids.get(1)) + ") : (" + self.expr(n.kids.get(2)) + "))"
        }
        if n.kind == "Cast" {
            if n.kids.length() == 0 {
                return "0"
            }
            return "((" + self.ctype(n.text) + ")" + self.expr(n.kids.get(0)) + ")"
        }
        if n.kind == "Is" {
            if n.kids.length() == 0 {
                return "0"
            }
            String operandType = self.typeOf(n.kids.get(0))
            String operandBase = self.isTypeBase(operandType)
            String target = simpleTypeUseName(n.text)
            String objectExpr = self.expr(n.kids.get(0))
            if target == "Any" {
                if !self.typeCanHoldReference(operandType) { return "0" }
                return "((" + objectExpr + " != NULL) ? 1 : 0)"
            }
            if self.isReferenceTarget(target) {
                if !self.typeCanHoldReference(operandType) { return "0" }
                List<String> matches = self.isMatchingClasses(target)
                if matches.length() == 0 { return "0" }
                String checks = ""
                Int mi = 0
                while mi < matches.length() {
                    if mi > 0 { checks = checks + " || " }
                    checks = checks + "(((rt_header *)(" + objectExpr + "))->type == &RT_TYPE_XN_" + matches.get(mi) + ")"
                    mi = mi + 1
                }
                return "((" + objectExpr + " == NULL) ? 0 : (" + checks + "))"
            }
            if operandBase == target { return "1" }
            return "0"
        }
        if n.kind == "Unary" {
            if n.kids.length() == 0 {
                return "0"
            }
            String operand = self.expr(n.kids.get(0))
            Bool wideLiteral = n.kids.get(0).kind == "Int" && !self.intLiteralFits64(n.kids.get(0).text)
            if n.text == "-" && (self.typeOf(n.kids.get(0)) == "Int128" || wideLiteral) {
                return "-(" + operand + ")"
            }
            // Int 语义是 32 位回绕，但字面量本身超出 32 位范围时不能回绕：
            // 否则 `-3750763034362895579 as Long` 会被截成 int32（fnv64 的
            // offset basis、crc64 的生成多项式都因此算错）。
            Bool literalExceedsInt = n.kids.get(0).kind == "Int" && !self.intLiteralFits32(n.kids.get(0).text)
            if self.typeOf(n.kids.get(0)) == "Int" && n.text == "-" && !literalExceedsInt {
                return "xn_int_wrap(-(" + operand + "))"
            }
            if self.typeOf(n.kids.get(0)) == "Int" && n.text == "-" {
                return "-(" + operand + ")"
            }
            return "(" + n.text + operand + ")"
        }
        if n.kind == "Index" {
            if n.kids.length() < 2 {
                return "0"
            }
            String bt = self.typeOf(n.kids.get(0))
            return self.arrayGet(bt, self.expr(n.kids.get(0)), self.expr(n.kids.get(1)))
        }
        if n.kind == "Name" {
            return self.nameExpr(n.text)
        }
        if n.kind == "New" {
            if n.text == "Channel" || n.text.startsWith("Channel<") {
                String capacity = "1"
                if n.kids.length() > 0 { capacity = self.expr(n.kids.get(0)) }
                String ops = "NULL"
                if n.text.startsWith("Channel<") {
                    String elem = n.text.substring(8, n.text.length() - 9)
                    if elem == "Int128" || self.isResult(elem) { ops = "&xn_channel_box_ops" }
                }
                return "xrt_channel_new((size_t)(" + capacity + "), " + ops + ")"
            }
            String suffix = ""
            AstNode newClass = self.classByName(n.text)
            if newClass.kind != "None" {
                List<AstNode> ctors = self.ctorsOf(newClass)
                if ctors.length() > 0 {
                    Int firstArity = self.paramsOf(ctors.get(0)).length()
                    if n.kids.length() != firstArity {
                        suffix = "_" + str(n.kids.length())
                    }
                }
            }
            String b = "xn_Cls_" + n.text + "_new" + suffix + "("
            Int ni = 0
            while ni < n.kids.length() {
                if ni > 0 {
                    b = b + ", "
                }
                b = b + self.expr(n.kids.get(ni))
                ni = ni + 1
            }
            return b + ")"
        }
        if n.kind == "Binary" {
            String lt = self.typeOf(n.kids.get(0))
            String rt = self.typeOf(n.kids.get(1))
            String a = self.expr(n.kids.get(0))
            String b = self.expr(n.kids.get(1))
            if n.text == "+" && lt == "String" && rt == "String" {
                String t1 = self.temp()
                String t2 = self.temp()
                return "({ rt_string *" + t1 + " = " + a + "; rt_string *" + t2 + " = " + b + "; xn_concat(" + t1 + ", " + t2 + "); })"
            }
            if lt == "String" && rt == "String" {
                if n.text == "==" {
                    return "xn_str_eq(" + a + ", " + b + ")"
                }
                if n.text == "!=" {
                    return "(!xn_str_eq(" + a + ", " + b + "))"
                }
            }
            if (lt == "Long" || lt == "Int64" || lt == "Int32") && (rt == "Int" || rt == "Int32" || rt == "Int64" || rt == "Long") {
                if n.text == "<<" {
                    return "xn_long_shl(" + a + ", " + b + ")"
                }
                if n.text == ">>" {
                    return "xn_long_shr(" + a + ", " + b + ")"
                }
            }
            if lt == "Int" && rt == "Int" {
                if n.text == "<<" {
                    return "xn_int_shl(" + a + ", " + b + ")"
                }
                if n.text == ">>" {
                    return "xn_int_shr(" + a + ", " + b + ")"
                }
                if n.text == "+" || n.text == "-" || n.text == "*" || n.text == "/" ||
                   n.text == "%" || n.text == "&" || n.text == "|" || n.text == "^" {
                    return "xn_int_wrap((" + a + " " + n.text + " " + b + "))"
                }
            }
            return "(" + a + " " + n.text + " " + b + ")"
        }
        if n.kind == "MethodCall" {
            if n.kids.length() < 1 {
                return "0"
            }
            String bv = self.expr(n.kids.get(0))
            String bt = self.typeOf(n.kids.get(0))
            return self.methodExpr(bv, bt, n.text, n, 1)
        }
        if n.kind == "Call" {
            if n.text == "super.deinit" {
                AstNode cur = self.classByName(self.curClass)
                String base = ""
                if cur.kind != "None" { base = self.baseNameOf(cur) }
                if base != "" { return "xn_Cls_" + base + "_deinit((void *)self)" }
                return "((void)0)"
            }
            Int fvi = self.varIndex(n.text)
            if fvi >= 0 && self.isFunctionType(self.varTypes.get(fvi)) {
                return self.closureCall(self.varTypes.get(fvi), self.nameExpr(n.text), n)
            }
            Int ffi = ffiIndex(n.text)
            if ffi >= 0 && n.text != "diagnoseRaw" && n.text != "exitRaw" &&
               n.text != "nowMonoRaw" && n.text != "nowWallRaw" &&
               n.text != "resourceExistsRaw" && n.text != "resourceCountRaw" &&
               n.text != "readResourceTextRaw" && n.text != "fileExistsRaw" &&
               n.text != "readFile" && n.text != "listFiles" && n.text != "platformRaw" &&
               n.text != "readFileTextRaw" && n.text != "readFileTextError" {
                if self.ffiEntryOk(ffi) {
                    String wb = "xn_ffi_" + n.text + "("
                    Int epi = self.ffiErrParamIndex(ffi)
                    Int fi = 0
                    while fi < n.kids.length() {
                        if fi > 0 {
                            wb = wb + ", "
                        }
                        String av = self.expr(n.kids.get(fi))
                        if fi == epi {
                            av = "&" + av
                        }
                        wb = wb + av
                        fi = fi + 1
                    }
                    return wb + ")"
                }
                String b = ffiCName(n.text) + "("
                Int fi = 0
                while fi < n.kids.length() {
                    if fi > 0 {
                        b = b + ", "
                    }
                    b = b + self.expr(n.kids.get(fi))
                    fi = fi + 1
                }
                return b + ")"
            }
            if n.text == "AtomicInt" || n.text == "AtomicBool" {
                String av = "0"
                if n.kids.length() > 0 { av = self.expr(n.kids.get(0)) }
                if n.text == "AtomicInt" { return "xrt_atomic_int_new((int64_t)(" + av + "))" }
                return "xrt_atomic_bool_new((int)(" + av + "))"
            }
            if n.text == "AtomicRef" {
                String av = "NULL"
                if n.kids.length() > 0 { av = self.expr(n.kids.get(0)) }
                return "xdkc_atomic_ref_new((void *)(" + av + "))"
            }
            if n.text == "Channel" || n.text.startsWith("Channel<") {
                String av = "1"
                if n.kids.length() > 0 { av = self.expr(n.kids.get(0)) }
                String ops = "NULL"
                if n.text.startsWith("Channel<") {
                    String elem = n.text.substring(8, n.text.length() - 9)
                    if elem == "Int128" || self.isResult(elem) { ops = "&xn_channel_box_ops" }
                }
                return "xrt_channel_new((size_t)(" + av + "), " + ops + ")"
            }
            if n.text == "Mutex" {
                String av = "NULL"
                if n.kids.length() > 0 { av = "((void *)(intptr_t)(" + self.expr(n.kids.get(0)) + "))" }
                return "xrt_mutex_new(" + av + ", NULL)"
            }
            if n.text == "Context.background" {
                return "xrt_context_background()"
            }
            if n.text == "Context.withCancel" {
                String av = "NULL"
                if n.kids.length() > 0 { av = self.expr(n.kids.get(0)) }
                return "xrt_context_child(" + av + ")"
            }
            if n.text == "Context.withDeadline" {
                String pv = "NULL"
                String dv = "0"
                if n.kids.length() > 0 { pv = self.expr(n.kids.get(0)) }
                if n.kids.length() > 1 { dv = self.expr(n.kids.get(1)) }
                return "xrt_context_with_deadline(" + pv + ", " + dv + ")"
            }
            if n.text == "Context.withTimeout" {
                String pv = "NULL"
                String tv = "0"
                if n.kids.length() > 0 { pv = self.expr(n.kids.get(0)) }
                if n.kids.length() > 1 { tv = self.expr(n.kids.get(1)) }
                return "xrt_context_with_timeout(" + pv + ", " + tv + ")"
            }
            if n.text == "TaskGroup.create" {
                String av = "NULL"
                if n.kids.length() > 0 { av = self.expr(n.kids.get(0)) }
                return "xrt_task_group_new(" + av + ")"
            }
            if n.text == "listFiles" {
                String a = "rt_string_from_c(\"\")"
                if n.kids.length() > 0 {
                    a = self.expr(n.kids.get(0))
                }
                return "rt_string_from_c(mini_list_x(" + a + "->bytes, " + a + "->len))"
            }
            if n.text == "readFile" {
                String a = "rt_string_from_c(\"\")"
                if n.kids.length() > 0 {
                    a = self.expr(n.kids.get(0))
                }
                return "rt_string_from_c(mini_read_file(" + a + "->bytes, " + a + "->len))"
            }
            if n.text == "diagnoseRaw" {
                String a = "rt_string_from_c(\"\")"
                if n.kids.length() > 0 {
                    a = self.expr(n.kids.get(0))
                }
                return "xdkc_diagnose_rc(" + a + "->bytes, " + a + "->len)"
            }
            if n.text == "exitRaw" {
                String a = "0"
                if n.kids.length() > 0 {
                    a = self.expr(n.kids.get(0))
                }
                return "xdkc_exit_rc((int32_t)" + a + ")"
            }
            if n.text == "nowMonoRaw" {
                return "xdkc_now_mono_ms()"
            }
            if n.text == "nowWallRaw" {
                return "xdkc_now_wall_ms()"
            }
            if n.text == "resourceExistsRaw" {
                String a = "rt_string_from_c(\"\")"
                if n.kids.length() > 0 {
                    a = self.expr(n.kids.get(0))
                }
                return "xdkc_p_resource_exists(" + a + "->bytes, " + a + "->len)"
            }
            if n.text == "readResourceTextRaw" {
                String a = "rt_string_from_c(\"\")"
                if n.kids.length() > 0 {
                    a = self.expr(n.kids.get(0))
                }
                return "rt_string_from_c(xdkc_p_read_resource_text(" + a + "->bytes, " + a + "->len))"
            }
            if n.text == "resourceCountRaw" {
                return "xdkc_p_resource_count()"
            }
            if n.text == "readFileTextRaw" {
                String a = "rt_string_from_c(\"\")"
                if n.kids.length() > 0 {
                    a = self.expr(n.kids.get(0))
                }
                return "rt_string_from_c(xdkc_read_file_text(" + a + "->bytes, " + a + "->len))"
            }
            if n.text == "readFileTextError" {
                return "xdkc_read_file_text_error()"
            }
            if n.text == "fileExistsRaw" {
                String a = "rt_string_from_c(\"\")"
                if n.kids.length() > 0 {
                    a = self.expr(n.kids.get(0))
                }
                return "mini_file_exists(" + a + "->bytes, " + a + "->len)"
            }
            if n.text == "platformRaw" {
                return "rt_string_from_c(mini_platform())"
            }
            if n.text == "Ok" {
                String a = "0"
                if n.kids.length() > 0 {
                    a = self.expr(n.kids.get(0))
                }
                if self.isGenericResult(self.curRet) {
                    return "(xn_Result){ .ok = 1, " + self.resultInitField(self.curRet, a) + " }"
                }
                return "(" + self.ctype(self.curRet) + "){1, " + a + ", 0}"
            }
            if n.text == "Err" {
                String a = "rt_string_from_c(\"\")"
                if n.kids.length() > 0 {
                    a = self.expr(n.kids.get(0))
                }
                if self.isGenericResult(self.curRet) {
                    return "(xn_Result){ .ok = 0, .err = (void *)(" + a + ") }"
                }
                return "(" + self.ctype(self.curRet) + "){0, 0, " + a + "}"
            }
            if n.text == "print" {
                String at = "Any"
                if n.kids.length() > 0 {
                    at = self.typeOf(n.kids.get(0))
                }
                String pat = at
                if pat.length() > 1 && pat.substring(pat.length() - 1, 1) == "?" {
                    pat = pat.substring(0, pat.length() - 1)
                }
                String av = "0"
                if n.kids.length() > 0 {
                    av = self.expr(n.kids.get(0))
                }
                if pat == "Int" {
                    return "xn_print_int(" + av + ")"
                }
                if pat == "Long" || pat == "Int64" {
                    return "xn_print_long(" + av + ")"
                }
                if pat == "Int128" {
                    return "xn_print_int128(" + av + ")"
                }
                if pat == "Double" || pat == "Float" {
                    return "xn_print_double(" + av + ")"
                }
                if pat == "Bool" {
                    return "xn_print_bool(" + av + ")"
                }
                if pat == "Char" {
                    return "xn_print_str(xn_str_char(" + av + "))"
                }
                return "xn_print_str(" + av + ")"
            }
            if n.text == "str" {
                if n.kids.length() == 0 {
                    return "rt_string_from_c(\"\")"
                }
                String at = self.typeOf(n.kids.get(0))
                String pat = at
                if pat.length() > 1 && pat.substring(pat.length() - 1, 1) == "?" {
                    pat = pat.substring(0, pat.length() - 1)
                }
                String av = self.expr(n.kids.get(0))
                if pat == "String" {
                    return av
                }
                if pat == "Double" || pat == "Float" {
                    return "xn_str_double(" + av + ")"
                }
                if pat == "Bool" {
                    return "xn_str_bool(" + av + ")"
                }
                if pat == "Char" {
                    return "xn_str_char(" + av + ")"
                }
                if pat == "Long" || pat == "Int64" {
                    return "xn_str_long(" + av + ")"
                }
                if pat == "Int128" {
                    return "xn_str_int128(" + av + ")"
                }
                return "xn_str_int(" + av + ")"
            }
            Int dot = lastDot(n.text)
            if dot >= 0 {
                String base = n.text.substring(0, dot)
                String mth = n.text.substring(dot + 1, n.text.length() - dot - 1)
                String bv = self.pathExpr(base)
                String bt = self.pathType(base)
                if bt == "AtomicInt" {
                    if mth == "load" { return "xrt_atomic_int_load(" + bv + ")" }
                    if mth == "store" {
                        return "xrt_atomic_int_store(" + bv + ", " + self.expr(n.kids.get(0)) + ")"
                    }
                    if mth == "cas" || mth == "compareExchange" {
                        return "((xrt_atomic_int_cas(" + bv + ", " + self.expr(n.kids.get(0)) + ", " + self.expr(n.kids.get(1)) + ") != 0) ? 1 : 0)"
                    }
                }
                if bt == "AtomicBool" {
                    if mth == "load" { return "xrt_atomic_bool_load(" + bv + ")" }
                    if mth == "store" {
                        return "xrt_atomic_bool_store(" + bv + ", " + self.expr(n.kids.get(0)) + ")"
                    }
                    if mth == "cas" || mth == "compareExchange" {
                        return "((xrt_atomic_bool_cas(" + bv + ", " + self.expr(n.kids.get(0)) + ", " + self.expr(n.kids.get(1)) + ") != 0) ? 1 : 0)"
                    }
                }
                if bt.indexOf("AtomicRef<") == 0 {
                    if mth == "load" { return "((rt_string *)xrt_atomic_ref_load(" + bv + "))" }
                    if mth == "store" {
                        return "xrt_atomic_ref_store(" + bv + ", (void *)(" + self.expr(n.kids.get(0)) + "))"
                    }
                    if mth == "cas" || mth == "compareExchange" {
                        return "((xrt_atomic_ref_cas(" + bv + ", (void *)(" + self.expr(n.kids.get(0)) + "), (void *)(" + self.expr(n.kids.get(1)) + ")) != 0) ? 1 : 0)"
                    }
                }
                if bt.indexOf("Channel<") == 0 {
                    String elementType = bt.substring(8, bt.length() - 9)
                    if mth == "send" {
                        if elementType == "Int" { return "xn_channel_send_int(" + bv + ", " + self.expr(n.kids.get(0)) + ", " + self.curCtxExpr + ")" }
                        if elementType == "Double" { return "xn_channel_send_double(" + bv + ", " + self.expr(n.kids.get(0)) + ", " + self.curCtxExpr + ")" }
                        if elementType == "Int128" { return "xn_channel_send_int128(" + bv + ", " + self.expr(n.kids.get(0)) + ", " + self.curCtxExpr + ")" }
                        if elementType == "Result<Int,String>" { return "xn_channel_send_result_is(" + bv + ", " + self.expr(n.kids.get(0)) + ", " + self.curCtxExpr + ")" }
                        if self.isResult(elementType) { return "xn_channel_send_result(" + bv + ", " + self.expr(n.kids.get(0)) + ", " + self.curCtxExpr + ")" }
                        return "xn_channel_send_ptr(" + bv + ", (void *)(" + self.expr(n.kids.get(0)) + "), " + self.curCtxExpr + ")"
                    }
                    if mth == "receive" {
                        if elementType == "Int" { return "xn_channel_recv_int(" + bv + ", " + self.curCtxExpr + ")" }
                        if elementType == "Double" { return "xn_channel_recv_double(" + bv + ", " + self.curCtxExpr + ")" }
                        if elementType == "Int128" { return "xn_channel_recv_int128(" + bv + ", " + self.curCtxExpr + ")" }
                        if elementType == "Result<Int,String>" { return "xn_channel_recv_result_is(" + bv + ", " + self.curCtxExpr + ")" }
                        if self.isResult(elementType) { return "xn_channel_recv_result(" + bv + ", " + self.curCtxExpr + ")" }
                        return "xn_channel_recv_ptr(" + bv + ", " + self.curCtxExpr + ")"
                    }
                    if mth == "close" { return "xrt_channel_close(" + bv + ")" }
                }
                if bt == "Mutex" || bt.indexOf("Mutex<") == 0 {
                    if mth == "withLock" && n.kids.length() > 0 {
                        AstNode lam = n.kids.get(0)
                        Int li = self.lambdaIndex(lam)
                        return "xn_mutex_lock(" + bv + ", " + self.expr(lam) + ", xn_lock_body_" + str(li) + ")"
                    }
                }
                if bt == "Context" {
                    if mth == "isCancelled" { return "xrt_context_cancelled(" + bv + ")" }
                    if mth == "cancel" { return "xrt_context_cancel(" + bv + ")" }
                    if mth == "wait" { return "xrt_context_wait(" + bv + ")" }
                }
                if bt == "TaskGroup" {
                    if mth == "spawn" && n.kids.length() > 0 {
                        AstNode lam = n.kids.get(0)
                        Int li = self.lambdaIndex(lam)
                        return "xn_task_spawn(" + bv + ", " + self.expr(lam) + ", xn_task_body_" + str(li) + ")"
                    }
                    if mth == "cancel" { return "xrt_task_group_cancel(" + bv + ")" }
                    if mth == "close" { return "xn_task_group_close(" + bv + ")" }
                }
                if bt == "Task" || bt.indexOf("Task<") == 0 {
                    if mth == "join" { return "xn_task_join(" + bv + ")" }
                    if mth == "joinDeadline" {
                        String dl = "0"
                        if n.kids.length() > 0 { dl = self.expr(n.kids.get(0)) }
                        return "xn_task_join_deadline(" + bv + ", " + dl + ")"
                    }
                }
                if bt == "Bytes" {
                    if mth == "fromString" {
                        if n.kids.length() > 0 {
                            return "xrt_bytes_from_string(" + self.expr(n.kids.get(0)) + "->bytes, " + self.expr(n.kids.get(0)) + "->len)"
                        }
                        return "xrt_bytes_new()"
                    }
                    if mth == "alloc" {
                        if n.kids.length() > 0 {
                            return "xrt_bytes_alloc_checked(" + self.expr(n.kids.get(0)) + ")"
                        }
                        return "xrt_bytes_new()"
                    }
                    if mth == "empty" {
                        return "xrt_bytes_new()"
                    }
                    if mth == "length" {
                        return "((int64_t)xrt_bytes_len(" + bv + "))"
                    }
                    if mth == "get" {
                        return "((int64_t)xrt_bytes_get(" + bv + ", " + self.expr(n.kids.get(0)) + "))"
                    }
                    if mth == "slice" {
                        return "xrt_bytes_slice(" + bv + ", " + self.expr(n.kids.get(0)) + ", " + self.expr(n.kids.get(1)) + ")"
                    }
                    if mth == "set" {
                        return "xrt_bytes_set(" + bv + ", " + self.expr(n.kids.get(0)) + ", " + self.expr(n.kids.get(1)) + ")"
                    }
                    if mth == "append" {
                        return "xrt_bytes_append(" + bv + ", " + self.expr(n.kids.get(0)) + ")"
                    }
                    if mth == "push" {
                        return "xrt_bytes_push(" + bv + ", " + self.expr(n.kids.get(0)) + ")"
                    }
                    if mth == "toString" {
                        return "xn_bytes_to_string(" + bv + ")"
                    }
                }
                if bt == "String" {
                    if mth == "length" {
                        return "((int64_t)" + bv + "->len)"
                    }
                    if mth == "get" {
                        if n.kids.length() > 0 {
                            return "((int64_t)(unsigned char)" + bv + "->bytes[" + self.expr(n.kids.get(0)) + "])"
                        }
                        return "0"
                    }
                    if mth == "indexOf" || mth == "indexOfByte" {
                        if n.kids.length() > 0 {
                            return "xn_str_indexof(" + bv + ", " + self.expr(n.kids.get(0)) + ")"
                        }
                        return "-1"
                    }
                    if mth == "substring" {
                        if n.kids.length() >= 2 {
                            return "xn_str_substr(" + bv + ", " + self.expr(n.kids.get(0)) + ", " + self.expr(n.kids.get(1)) + ")"
                        }
                        return "rt_string_from_c(\"\")"
                    }
                    if mth == "charAt" {
                        if n.kids.length() > 0 {
                            return "xn_str_substr(" + bv + ", " + self.expr(n.kids.get(0)) + ", 1)"
                        }
                        return "rt_string_from_c(\"\")"
                    }
                    if mth == "trim" {
                        return "xn_str_trim(" + bv + ")"
                    }
                    if mth == "toUpper" || mth == "toLower" {
                        String up = "0"
                        if mth == "toUpper" {
                            up = "1"
                        }
                        return "xn_str_case(" + bv + ", " + up + ")"
                    }
                    if mth == "replace" && n.kids.length() > 1 {
                        return "xn_str_replace(" + bv + ", " + self.expr(n.kids.get(0)) + ", " + self.expr(n.kids.get(1)) + ")"
                    }
                    if mth == "startsWith" {
                        if n.kids.length() > 0 {
                            return "xn_str_startswith(" + bv + ", " + self.expr(n.kids.get(0)) + ")"
                        }
                        return "0"
                    }
                    if mth == "endsWith" {
                        if n.kids.length() > 0 {
                            return "xn_str_endswith(" + bv + ", " + self.expr(n.kids.get(0)) + ")"
                        }
                        return "0"
                    }
                    if mth == "split" {
                        if n.kids.length() > 0 {
                            return "xn_str_split(" + bv + ", " + self.expr(n.kids.get(0)) + ")"
                        }
                        return "xn_arr_s_new(4)"
                    }
                }
                if self.isSet(bt) {
                    return self.setMethodExpr(bv, bt, mth, n, 0, false)
                }
                if self.isResult(bt) {
                    if mth == "isOk" {
                        return "((" + bv + ").ok != 0)"
                    }
                    if mth == "isErr" {
                        return "((" + bv + ").ok == 0)"
                    }
                    if mth == "value" {
                        if self.isGenericResult(bt) {
                            return self.resultValueCExpr(bt, bv)
                        }
                        return "((" + bv + ").value)"
                    }
                    if mth == "error" {
                        if self.isGenericResult(bt) {
                            return "((" + bv + ").err)"
                        }
                        return "((" + bv + ").error)"
                    }
                    if mth == "unwrapOr" {
                        String d = "0"
                        if n.kids.length() > 0 {
                            d = self.expr(n.kids.get(0))
                        }
                        if self.isGenericResult(bt) {
                            return "((" + bv + ").ok ? " + self.resultValueExpr(bt, bv) + " : " + d + ")"
                        }
                        return "((" + bv + ").ok ? (" + bv + ").value : " + d + ")"
                    }
                }
                if self.isArray(bt) {
                    if mth == "length" {
                        return "((int64_t)" + bv + "->len)"
                    }
                    if mth == "copy" {
                        return self.arrayCName(bt) + "_copy(" + bv + ")"
                    }
                    if mth == "get" {
                        if n.kids.length() > 0 {
                            return self.arrayGet(bt, bv, self.expr(n.kids.get(0)))
                        }
                        return "0"
                    }
                    if mth == "push" {
                        if n.kids.length() > 0 {
                            return self.arrayPush(bt, bv, self.expr(n.kids.get(0)))
                        }
                        return "0"
                    }
                    if mth == "set" {
                        if n.kids.length() > 1 {
                            return self.arrayCName(bt) + "_set(" + bv + ", " + self.expr(n.kids.get(0)) + ", " + self.expr(n.kids.get(1)) + ")"
                        }
                        return "0"
                    }
                    if mth == "insert" {
                        if n.kids.length() > 1 {
                            return self.arrayCName(bt) + "_insert(" + bv + ", " + self.expr(n.kids.get(0)) + ", " + self.expr(n.kids.get(1)) + ")"
                        }
                        return "0"
                    }
                    if mth == "remove" {
                        if n.kids.length() > 0 {
                            return self.arrayCName(bt) + "_remove(" + bv + ", " + self.expr(n.kids.get(0)) + ")"
                        }
                        return "0"
                    }
                    if mth == "join" {
                        if n.kids.length() > 0 {
                            return "xn_arr_s_join(" + bv + ", " + self.expr(n.kids.get(0)) + ")"
                        }
                        return "rt_string_from_c(\"\")"
                    }
                    if mth == "clear" {
                        return "(" + bv + "->len = 0)"
                    }
                    if mth == "tryGet" && n.kids.length() > 0 {
                        String index = self.expr(n.kids.get(0))
                        String resultTy = "Result<" + self.elementType(bt) + ",Error>"
                        String ok = "(xn_Result){ .ok = 1, " + self.resultInitField(resultTy, self.arrayGet(bt, bv, index)) + " }"
                        String err = "(xn_Result){ .ok = 0, .err = (void *)xn_builtin_error_new(0, \"tryGet: index out of range\") }"
                        return "((" + index + " >= 0 && " + index + " < (int64_t)" + bv + "->len) ? " + ok + " : " + err + ")"
                    }
                    if mth == "tryRemove" && n.kids.length() > 0 {
                        String index = self.expr(n.kids.get(0))
                        return self.arrayCName(bt) + "_try_remove(" + bv + ", " + index + ")"
                    }
                    if (mth == "trySet" || mth == "tryInsert") && n.kids.length() > 1 {
                        String index = self.expr(n.kids.get(0))
                        String value = self.expr(n.kids.get(1))
                        String call = ""
                        if mth == "trySet" {
                            call = self.arrayCName(bt) + "_set(" + bv + ", " + index + ", " + value + ")"
                        } else {
                            call = self.arrayCName(bt) + "_insert(" + bv + ", " + index + ", " + value + ")"
                        }
                        String bound = " < "
                        if mth == "tryInsert" { bound = " <= " }
                        String err = "(xn_Result){ .ok = 0, .err = (void *)xn_builtin_error_new(0, \"" + mth + ": index out of range\") }"
                        return "((" + index + " >= 0 && " + index + bound + "(int64_t)" + bv + "->len) ? (" + call + ", (xn_Result){ .ok = 1 }) : " + err + ")"
                    }
                }
                if self.isMap(bt) {
                    return self.mapMethodExpr(bv, bt, mth, n, 0, false)
                }
                if self.isClass(bt) {
                    String fty = self.fieldType(bt, mth)
                    if self.isFunctionType(fty) {
                        return self.closureCall(fty, bv + "->" + mth, n)
                    }
                }
                if self.isProtocol(bt) {
                    String pb = "xn_proto_" + bt + "_" + mth + "(" + bv
                    Int pi = 0
                    while pi < n.kids.length() {
                        pb = pb + ", " + self.expr(n.kids.get(pi))
                        pi = pi + 1
                    }
                    return pb + ")"
                }
                String b = "xn_Cls_" + bt + "_" + mth + "("
                if self.isClass(bt) && !self.isStaticMethod(bt, mth) {
                    b = b + bv
                }
                Int di = 0
                Bool firstArg = !(self.isClass(bt) && !self.isStaticMethod(bt, mth))
                if self.isClass(bt) && self.isStaticMethod(bt, mth) {
                    firstArg = true
                }
                while di < n.kids.length() {
                    if firstArg {
                        firstArg = false
                    } else {
                        b = b + ", "
                    }
                    b = b + self.expr(n.kids.get(di))
                    di = di + 1
                }
                return b + ")"
            }
            String b = "xn_" + n.text + "("
            Int i = 0
            while i < n.kids.length() {
                if i > 0 {
                    b = b + ", "
                }
                b = b + self.expr(n.kids.get(i))
                i = i + 1
            }
            return b + ")"
        }
        if n.kind == "Member" {
            if n.kids.length() == 0 {
                return "0"
            }
            AstNode mb = n.kids.get(0)
            if mb.kind == "Name" && self.isDataEnum(mb.text) {
                return "xn_enum_" + mb.text + "_" + n.text
            }
            if mb.kind == "Name" && self.isEnumName(mb.text) {
                return "xn_enum_" + mb.text + "_" + n.text
            }
            String bt = self.typeOf(n.kids.get(0))
            String b = self.expr(n.kids.get(0))
            if self.isClass(bt) || (n.kids.get(0).kind == "Name" && n.kids.get(0).text == "self") {
                return b + "->" + n.text
            }
            return b + "." + n.text
        }
        self.fail("unsupported expression: " + n.kind)
        return "0"
    }

    Void local(AstNode st, String indent) {
        List<String> parts = st.text.split(" ")
        if parts.length() < 2 {
            self.fail("malformed local")
            return
        }
        String ty = parts.get(0)
        String name = parts.get(1)
        if self.isFunctionType(ty) {
            AstNode initNode = new AstNode("None", "", st.line, st.col)
            if st.kids.length() > 0 {
                initNode = st.kids.get(0)
            }
            if initNode.kind == "Lambda" {
                Int li = self.lambdaIndex(initNode)
                self.ensureLambdaCaptures(li, initNode)
                List<String> caps = []
                List<String> capTypes = []
                if li >= 0 {
                    caps = self.splitCaps(self.lambdaCaptures.get(li))
                    capTypes = self.splitCaps(self.lambdaCaptureTypes.get(li))
                    if self.lambdaOwners.get(li) == "" && self.curClass != "" {
                        self.lambdaOwners.set(li, self.curClass)
                    }
                }
                String selfTy = self.findVar("self")
                if self.curClass != "" && selfTy != "Any" && !self.listHas(caps, "self") {
                    caps.push("self")
                    capTypes.push(selfTy)
                    if li >= 0 {
                        self.lambdaCaptures.set(li, self.joinCaps(caps))
                        self.lambdaCaptureTypes.set(li, self.joinCaps(capTypes))
                    }
                }
                Bool selfCap = self.containsVarUse(initNode, name)
                if selfCap {
                    List<String> keepNames = []
                    List<String> keepTypes = []
                    Int ki = 0
                    while ki < caps.length() {
                        if caps.get(ki) != name {
                            keepNames.push(caps.get(ki))
                            keepTypes.push(capTypes.get(ki))
                        }
                        ki = ki + 1
                    }
                    caps = keepNames
                    capTypes = keepTypes
                    caps.push(name)
                    capTypes.push(ty)
                    if li >= 0 {
                        self.lambdaCaptures.set(li, self.joinCaps(caps))
                        self.lambdaCaptureTypes.set(li, self.joinCaps(capTypes))
                    }
                }
                Int selfIdx = -1
                Int sci = 0
                while sci < caps.length() {
                    if caps.get(sci) == name {
                        selfIdx = sci
                    }
                    sci = sci + 1
                }
                self.emit(indent + self.fnPtrDecl(ty, name) + ";")
                String env = name + "_env"
                if caps.length() > 0 {
                    self.emit(indent + "void **" + env + " = (void **)malloc(sizeof(void *) * " + str(caps.length()) + ");")
                    Int ci = 0
                    while ci < caps.length() {
                        if ci != selfIdx {
                            String box = self.temp()
                            String ct = self.ctype(capTypes.get(ci))
                            self.emit(indent + "{ " + ct + " *" + box + " = (" + ct + " *)malloc(sizeof(" + ct + ")); *" + box + " = " + caps.get(ci) + "; " + env + "[" + str(ci) + "] = " + box + "; }")
                            if self.isGcRefType(capTypes.get(ci)) {
                                self.emit(indent + "rt_gc_root_add((void *)" + caps.get(ci) + ");")
                            }
                        }
                        ci = ci + 1
                    }
                    self.emit(indent + name + ".env = (void *)" + env + ";")
                } else {
                    self.emit(indent + name + ".env = 0;")
                }
                self.emit(indent + name + ".fn = (void *)" + self.lambdaName(initNode) + ";")
                if selfIdx >= 0 {
                    String selfBox = self.temp()
                    String selfCt = self.ctype(ty)
                    self.emit(indent + "{ " + selfCt + " *" + selfBox + " = (" + selfCt + " *)malloc(sizeof(" + selfCt + ")); *" + selfBox + " = " + name + "; " + env + "[" + str(selfIdx) + "] = " + selfBox + "; }")
                }
            } else {
                String init = "{0, 0}"
                if st.kids.length() > 0 {
                    init = self.expr(initNode)
                }
                self.emit(indent + self.fnPtrDecl(ty, name) + " = " + init + ";")
            }
            self.addVar(ty, name)
            return
        }
        if self.isSet(ty) && st.kids.length() > 0 && st.kids.get(0).kind == "ArrayLit" {
            AstNode lit = st.kids.get(0)
            Bool stringSet = ty == "Set<String>"
            Bool genericSet = self.isGenericSet(ty)
            String elemTy = self.setElementOf(ty)
            String ek = self.kindOf(elemTy)
            if genericSet {
                if ek == "-1" { self.fail("generic Set does not support element type: " + ty); return }
                self.registerGenericSet(ty)
                self.emit(indent + "xn_set_g *" + name + " = xn_set_g_new(" + ek + ");")
            } else {
                self.emit(indent + (stringSet ? "xn_set_s *" : "xn_set_i *") + name + " = " + (stringSet ? "xn_set_s_new()" : "xn_set_i_new()") + ";")
            }
            Int si = 0
            while si < lit.kids.length() {
                String item = self.expr(lit.kids.get(si))
                if genericSet {
                    self.emit(indent + "xn_set_g_add(" + name + ", " + self.encodeOf(elemTy, item) + ");")
                } else {
                    self.emit(indent + (stringSet ? "xn_set_s_add(" : "xn_set_i_add(") + name + ", " + item + ");")
                }
                si = si + 1
            }
            self.addVar(ty, name)
            return
        }
        if self.isSet(ty) && st.kids.length() > 0 && st.kids.get(0).kind == "Call" && st.kids.get(0).text == "Set.of" {
            AstNode call = st.kids.get(0)
            Bool stringSet = ty == "Set<String>"
            Bool genericSet = self.isGenericSet(ty)
            String elemTy = self.setElementOf(ty)
            String ek = self.kindOf(elemTy)
            if genericSet {
                if ek == "-1" { self.fail("generic Set does not support element type: " + ty); return }
                self.registerGenericSet(ty)
                self.emit(indent + "xn_set_g *" + name + " = xn_set_g_new(" + ek + ");")
            } else {
                self.emit(indent + (stringSet ? "xn_set_s *" : "xn_set_i *") + name + " = " + (stringSet ? "xn_set_s_new()" : "xn_set_i_new()") + ";")
            }
            Int si = 0
            while si < call.kids.length() {
                String item = self.expr(call.kids.get(si))
                if genericSet {
                    self.emit(indent + "xn_set_g_add(" + name + ", " + self.encodeOf(elemTy, item) + ");")
                } else {
                    self.emit(indent + (stringSet ? "xn_set_s_add(" : "xn_set_i_add(") + name + ", " + item + ");")
                }
                si = si + 1
            }
            self.addVar(ty, name)
            return
        }
        if st.kids.length() > 0 && st.kids.get(0).kind == "Try" {
            AstNode tr = st.kids.get(0)
            if tr.kids.length() > 0 {
                String rt = self.typeOf(tr.kids.get(0))
                String tv = self.temp()
                self.emit(indent + self.ctype(rt) + " " + tv + " = " + self.expr(tr.kids.get(0)) + ";")
                self.emit(indent + "if (!" + tv + ".ok) {")
                self.emitDefers(indent + "  ", true)
                self.emit(indent + "  return " + tv + ";")
                self.emit(indent + "}")
                String valueExpr = tv + ".value"
                if ty == "Int" {
                    valueExpr = "xn_int_wrap(" + valueExpr + ")"
                }
                self.emit(indent + self.ctype(ty) + " " + name + " = " + valueExpr + ";")
                self.addVar(ty, name)
                return
            }
        }
        if ty == "Map<String,Int>" && st.kids.length() > 0 && st.kids.get(0).kind == "MapLit" {
            AstNode lit = st.kids.get(0)
            self.emit(indent + "xn_map_s_i *" + name + " = xn_map_s_i_new(4);")
            Int mi = 0
            while mi + 1 < lit.kids.length() {
                self.emit(indent + "xn_map_s_i_put(" + name + ", " + self.expr(lit.kids.get(mi)) + ", " + self.expr(lit.kids.get(mi + 1)) + ");")
                mi = mi + 2
            }
            self.addVar(ty, name)
            return
        }
        if ty == "Map<Int,Int>" && st.kids.length() > 0 && st.kids.get(0).kind == "MapLit" {
            AstNode lit = st.kids.get(0)
            self.emit(indent + "xn_map_i_i *" + name + " = xn_map_i_i_new(4);")
            Int mi = 0
            while mi + 1 < lit.kids.length() {
                self.emit(indent + "xn_map_i_i_put_replaced(" + name + ", " + self.expr(lit.kids.get(mi)) + ", " + self.expr(lit.kids.get(mi + 1)) + ");")
                mi = mi + 2
            }
            self.addVar(ty, name)
            return
        }
        if self.isMap(ty) && st.kids.length() > 0 && st.kids.get(0).kind == "MapLit" {
            AstNode lit = st.kids.get(0)
            String keyTy = self.mapKey(ty)
            String valTy = self.mapValue(ty)
            String kk = self.kindOf(keyTy)
            String vk = self.kindOf(valTy)
            if kk == "-1" || vk == "-1" { self.fail("generic Map does not support key/value type: " + ty); return }
            self.registerGenericMap(ty)
            self.emit(indent + "xn_map_g *" + name + " = xn_map_g_new(4, " + kk + ", " + vk + ");")
            Int mi = 0
            while mi + 1 < lit.kids.length() {
                self.emit(indent + "xn_map_g_put_replaced(" + name + ", " + self.encodeOf(keyTy, self.expr(lit.kids.get(mi))) + ", " + self.encodeOf(valTy, self.expr(lit.kids.get(mi + 1))) + ");")
                mi = mi + 2
            }
            self.addVar(ty, name)
            return
        }
        if self.isArray(ty) && st.kids.length() > 0 && st.kids.get(0).kind == "ArrayLit" {
            AstNode lit = st.kids.get(0)
            String ac = self.arrayCName(ty)
            self.emit(indent + ac + " *" + name + " = " + ac + "_new(" + str(lit.kids.length()) + ");")
            Int ai = 0
            while ai < lit.kids.length() {
                self.emit(indent + ac + "_push(" + name + ", " + self.expr(lit.kids.get(ai)) + ");")
                ai = ai + 1
            }
            self.addVar(ty, name)
            return
        }
        String init = "0"
        if st.kids.length() > 0 {
            init = self.expr(st.kids.get(0))
        }
        if ty == "Int" && st.kids.length() > 0 {
            init = "xn_int_wrap(" + init + ")"
        }
        self.emit(indent + self.ctype(ty) + " " + name + " = " + init + ";")
        self.addVar(ty, name)
    }

    Void stmt(AstNode st, String indent) {
        if st.kind == "Goto" {
            self.emit(indent + "goto " + st.text + ";")
            return
        }
        if st.kind == "Label" {
            self.emit(indent + st.text + ": ;")
            if st.kids.length() > 0 {
                self.stmt(st.kids.get(0), indent)
            }
            return
        }
        if st.kind == "Break" {
            if self.breakTargets.length() > 0 {
                String target = self.breakTargets.get(self.breakTargets.length() - 1)
                if target == "loop" {
                    self.emit(indent + "break;")
                } else {
                    self.emit(indent + "goto " + target + ";")
                }
            } else {
                self.emit(indent + "break;")
            }
            return
        }
        if st.kind == "Continue" {
            self.emit(indent + "continue;")
            return
        }
        if st.kind == "Throw" {
            if st.kids.length() > 0 {
                String v = self.expr(st.kids.get(0))
                self.emit(indent + "rt_fatal(" + v + "->bytes);")
            } else {
                self.emit(indent + "rt_fatal(\"throw\");")
            }
            self.emit(indent + "abort();")
            return
        }
        if st.kind == "Assign" {
            if st.kids.length() >= 2 {
                String lhs = self.expr(st.kids.get(0))
                AstNode rv = st.kids.get(1)
                AstNode lv = st.kids.get(0)
                if lv.kind == "Index" && lv.kids.length() >= 2 {
                    String at = self.typeOf(lv.kids.get(0))
                    if self.isArray(at) {
                        String ac = self.arrayCName(at)
                        self.emit(indent + ac + "_set(" + self.expr(lv.kids.get(0)) + ", " + self.expr(lv.kids.get(1)) + ", " + self.expr(rv) + ");")
                        return
                    }
                }
                if rv.kind == "ArrayLit" {
                    String lt = self.typeOf(st.kids.get(0))
                    if self.isArray(lt) {
                        String ac = self.arrayCName(lt)
                        self.emit(indent + lhs + " = " + ac + "_new(" + str(rv.kids.length()) + ");")
                        Int ai = 0
                        while ai < rv.kids.length() {
                            self.emit(indent + ac + "_push(" + lhs + ", " + self.expr(rv.kids.get(ai)) + ");")
                            ai = ai + 1
                        }
                        return
                    }
                }
                self.emit(indent + lhs + " = " + self.expr(rv) + ";")
            }
            return
        }
        if st.kind == "Switch" {
            if st.kids.length() < 2 {
                self.fail("malformed switch")
                return
            }
            String vt = self.typeOf(st.kids.get(0))
            String sv = self.temp()
            String swEnd = self.temp()
            self.breakTargets.push(swEnd)
            self.emit(indent + "{")
            self.emit(indent + "  " + self.ctype(vt) + " " + sv + " = " + self.expr(st.kids.get(0)) + ";")
            Int si = 1
            Bool hasDefault = false
            Bool first = true
            while si < st.kids.length() {
                AstNode clause = st.kids.get(si)
                if clause.kind == "Case" && clause.kids.length() >= 2 {
                    String cond = sv + " == " + self.expr(clause.kids.get(0))
                    if vt == "String" {
                        cond = "xn_str_eq(" + sv + ", " + self.expr(clause.kids.get(0)) + ")"
                    }
                    if first {
                        self.emit(indent + "  if (" + cond + ") {")
                        first = false
                    } else {
                        self.emit(indent + "  else if (" + cond + ") {")
                    }
                    self.blockBody(clause.kids.get(1), indent + "    ")
                    self.emit(indent + "  }")
                } else if clause.kind == "Default" {
                    hasDefault = true
                    if first {
                        self.emit(indent + "  if (1) {")
                    } else {
                        self.emit(indent + "  else {")
                    }
                    if clause.kids.length() > 0 {
                        self.blockBody(clause.kids.get(0), indent + "    ")
                    }
                    self.emit(indent + "  }")
                }
                si = si + 1
            }
            if !hasDefault && first {
                self.emit(indent + "  {}")
            }
            self.emit(indent + "  " + swEnd + ": ;")
            self.emit(indent + "}")
            self.breakTargets.remove(self.breakTargets.length() - 1)
            return
        }
        if st.kind == "ForRange" {
            if st.kids.length() < 3 {
                self.fail("malformed for-range")
                return
            }
            String sstart = self.temp()
            String send = self.temp()
            String svar = st.text.substring(st.text.indexOf(" ") + 1, st.text.length() - st.text.indexOf(" ") - 1)
            Bool inclusive = st.text.startsWith("...")
            self.emit(indent + "{")
            self.emit(indent + "  int64_t " + sstart + " = " + self.expr(st.kids.get(0)) + ";")
            self.emit(indent + "  int64_t " + send + " = " + self.expr(st.kids.get(1)) + ";")
            String cmp = inclusive ? " <= " : " < "
            self.emit(indent + "  for (int64_t " + svar + " = " + sstart + "; " + svar + cmp + send + "; " + svar + "++) {")
            Int mark = self.vars.length()
            self.addVar("Int", svar)
            self.breakTargets.push("loop")
            self.blockBody(st.kids.get(2), indent + "    ")
            self.breakTargets.remove(self.breakTargets.length() - 1)
            self.popTo(mark)
            self.emit(indent + "  }")
            self.emit(indent + "}")
            return
        }
        if st.kind == "ForIn" {
            if st.kids.length() < 2 {
                self.fail("malformed for-in")
                return
            }
            String arr = self.expr(st.kids.get(0))
            String et = self.elementType(self.typeOf(st.kids.get(0)))
            if et == "Any" {
                self.fail("for-in expects array")
                return
            }
            String it = self.temp()
            String ix = self.temp()
            String aty = self.typeOf(st.kids.get(0))
            String ac = self.arrayCName(aty)
            self.emit(indent + "{")
            self.emit(indent + "  " + ac + " *" + it + " = " + arr + ";")
            self.emit(indent + "  for (size_t " + ix + " = 0; " + ix + " < " + it + "->len; " + ix + "++) {")
            self.emit(indent + "    " + self.ctype(et) + " " + st.text + " = " + self.arrayGet(aty, it, ix) + ";")
            Int mark = self.vars.length()
            self.addVar(et, st.text)
            self.breakTargets.push("loop")
            self.blockBody(st.kids.get(1), indent + "    ")
            self.breakTargets.remove(self.breakTargets.length() - 1)
            self.popTo(mark)
            self.emit(indent + "  }")
            self.emit(indent + "}")
            return
        }
        if st.kind == "Local" {
            self.local(st, indent)
            return
        }
        if st.kind == "Return" {
            Bool err = false
            if st.kids.length() > 0 {
                AstNode rv = st.kids.get(0)
                if rv.kind == "Call" && rv.text == "Err" {
                    err = true
                }
            }
            self.emitDefers(indent, err)
            if st.kids.length() == 0 {
                self.emit(indent + "return;")
            } else {
                String returnExpr = self.expr(st.kids.get(0))
                if self.curRet == "Int" {
                    returnExpr = "xn_int_wrap(" + returnExpr + ")"
                }
                self.emit(indent + "return " + returnExpr + ";")
            }
            return
        }
        if st.kind == "ExprStmt" {
            if st.kids.length() > 0 {
                self.emit(indent + self.expr(st.kids.get(0)) + ";")
            }
            return
        }
        if st.kind == "If" {
            if st.kids.length() < 2 {
                self.fail("malformed if")
                return
            }
            self.emit(indent + "if (" + self.expr(st.kids.get(0)) + ") {")
            self.blockBody(st.kids.get(1), indent + "  ")
            self.emit(indent + "}")
            if st.kids.length() >= 3 {
                self.emit(indent + "else {")
                self.blockBody(st.kids.get(2), indent + "  ")
                self.emit(indent + "}")
            }
            return
        }
        if st.kind == "DoWhile" {
            if st.kids.length() < 2 {
                self.fail("malformed do-while")
                return
            }
            self.emit(indent + "do {")
            self.breakTargets.push("loop")
            self.blockBody(st.kids.get(0), indent + "  ")
            self.breakTargets.remove(self.breakTargets.length() - 1)
            self.emit(indent + "} while (" + self.expr(st.kids.get(1)) + ");")
            return
        }
        if st.kind == "While" {
            if st.kids.length() < 2 {
                self.fail("malformed while")
                return
            }
            self.emit(indent + "while (" + self.expr(st.kids.get(0)) + ") {")
            self.breakTargets.push("loop")
            self.blockBody(st.kids.get(1), indent + "  ")
            self.breakTargets.remove(self.breakTargets.length() - 1)
            self.emit(indent + "}")
            return
        }
        if st.kind == "Block" {
            self.emit(indent + "{")
            self.blockBody(st, indent + "  ")
            self.emit(indent + "}")
            return
        }
        self.fail("unsupported statement: " + st.kind)
    }

    Void emitDefers(String indent, Bool includeErr) {
        Int i = self.defers.length() - 1
        while i >= 0 {
            String isErr = self.deferErrs.get(i)
            if isErr != "errdefer" || includeErr {
                self.stmt(self.defers.get(i).kids.get(0), indent)
            }
            i = i - 1
        }
    }

    Void blockBody(AstNode block, String indent) {
        Int mark = self.vars.length()
        Int dmark = self.defers.length()
        Int i = 0
        while i < block.kids.length() && !self.hasError() {
            AstNode st = block.kids.get(i)
            if st.kind == "Defer" {
                self.defers.push(st)
                self.deferErrs.push(st.text)
            } else {
                self.stmt(st, indent)
            }
            i = i + 1
        }
        Int j = self.defers.length() - 1
        while j >= dmark {
            AstNode d = self.defers.get(j)
            self.stmt(d.kids.get(0), indent)
            j = j - 1
        }
        while self.defers.length() > dmark {
            self.defers.remove(self.defers.length() - 1)
            self.deferErrs.remove(self.deferErrs.length() - 1)
        }
        self.popTo(mark)
    }

    Bool methodStatic(AstNode m) {
        Int i = 0
        while i < m.kids.length() {
            if m.kids.get(i).kind == "Static" {
                return true
            }
            i = i + 1
        }
        return false
    }

    String methodSig(AstNode m, String cls) {
        String ret = self.ctype(self.retNode(m).text)
        Bool st = self.methodStatic(m)
        String sig = "static " + ret + " xn_Cls_" + cls + "_" + m.text + "("
        List<AstNode> ps = self.paramsOf(m)
        if st {
            if ps.length() == 0 {
                sig = sig + "void"
            }
        } else {
            sig = sig + "xn_Cls_" + cls + " *self"
        }
        Int i = 0
        while i < ps.length() {
            List<String> parts = ps.get(i).text.split(" ")
            if parts.length() >= 2 {
                if !st || i > 0 {
                    sig = sig + ", "
                }
                sig = sig + self.ctype(parts.get(0)) + " " + parts.get(1)
            }
            i = i + 1
        }
        return sig + ")"
    }

    Void method(AstNode m, String cls) {
        self.curClass = cls
        self.curRet = self.retNode(m).text
        String sig = self.methodSig(m, cls) + " {"
        self.emit(sig)
        self.popTo(0)
        if !self.methodStatic(m) {
            self.addVar(cls, "self")
        }
        List<AstNode> ps = self.paramsOf(m)
        Int pi = 0
        while pi < ps.length() {
            List<String> pps = ps.get(pi).text.split(" ")
            if pps.length() >= 2 {
                self.addVar(pps.get(0), pps.get(1))
            }
            pi = pi + 1
        }
        Int i = 0
        while i < m.kids.length() {
            AstNode k = m.kids.get(i)
            if k.kind == "Block" {
                self.blockBody(k, "  ")
            }
            i = i + 1
        }
        self.emit("}")
        self.emit("")
        self.curClass = ""
        self.curRet = "Int"
    }

    AstNode ctorOf(AstNode cls) {
        Int i = 0
        while i < cls.kids.length() {
            AstNode k = cls.kids.get(i)
            if k.kind == "Ctor" {
                return k
            }
            i = i + 1
        }
        return new AstNode("None", "", cls.line, cls.col)
    }

    List<AstNode> ctorsOf(AstNode cls) {
        List<AstNode> result = []
        Int i = 0
        while i < cls.kids.length() {
            if cls.kids.get(i).kind == "Ctor" {
                result.push(cls.kids.get(i))
            }
            i = i + 1
        }
        return result
    }

    AstNode deinitOf(AstNode cls) {
        Int i = 0
        while i < cls.kids.length() {
            if cls.kids.get(i).kind == "Deinit" {
                return cls.kids.get(i)
            }
            i = i + 1
        }
        return new AstNode("None", "", cls.line, cls.col)
    }

    String isTypeBase(String ty) {
        if ty.length() > 1 && ty.substring(ty.length() - 1, 1) == "?" {
            return ty.substring(0, ty.length() - 1)
        }
        return ty
    }

    Bool isSourceClass(String name) {
        Int i = 0
        while i < self.program.kids.length() {
            AstNode n = self.program.kids.get(i)
            if n.kind == "Class" && n.text == name {
                return true
            }
            i = i + 1
        }
        return false
    }

    Bool isSourceStruct(String name) {
        Int i = 0
        while i < self.program.kids.length() {
            AstNode n = self.program.kids.get(i)
            if n.kind == "Struct" && n.text == name {
                return true
            }
            i = i + 1
        }
        return false
    }

    Bool isSourceEnum(String name) {
        Int i = 0
        while i < self.program.kids.length() {
            AstNode n = self.program.kids.get(i)
            if n.kind == "Enum" && n.text == name {
                return true
            }
            i = i + 1
        }
        return false
    }

    Bool isValueTypeName(String ty) {
        String base = self.isTypeBase(ty)
        if base == "Int" || base == "Int64" || base == "Int32" || base == "UInt16" ||
           base == "Int128" || base == "Long" || base == "Float" || base == "Double" ||
           base == "Bool" || base == "Char" || base == "String" || base == "Bytes" ||
           base == "Unit" || base == "void" {
            return true
        }
        if base.length() >= 2 && base.substring(base.length() - 2, 2) == "[]" {
            return true
        }
        if base.length() > 5 && base.substring(0, 5) == "List<" { return true }
        if base.length() > 4 && base.substring(0, 4) == "Map<" { return true }
        if base.length() > 4 && base.substring(0, 4) == "Set<" { return true }
        if base.length() > 7 && base.substring(0, 7) == "Result<" { return true }
        if self.isFunctionType(base) { return true }
        if self.isSourceStruct(base) || self.isSourceEnum(base) { return true }
        return false
    }

    Bool isReferenceTarget(String target) {
        return self.isSourceClass(target) || self.isProtocol(target)
    }

    Bool typeCanHoldReference(String ty) {
        String base = self.isTypeBase(ty)
        if base == "Any" { return true }
        return !self.isValueTypeName(base)
    }

    Bool protocolIsOrExtends(String name, String target) {
        if name == target { return true }
        Int i = 0
        while i < self.program.kids.length() {
            AstNode n = self.program.kids.get(i)
            if n.kind == "Protocol" && n.text == name {
                Int j = 0
                while j < n.kids.length() {
                    AstNode k = n.kids.get(j)
                    if k.kind == "Extends" && self.protocolIsOrExtends(k.text, target) {
                        return true
                    }
                    j = j + 1
                }
            }
            i = i + 1
        }
        return false
    }

    Bool classImplementsProtocol(String className, String target) {
        AstNode cls = self.classByName(className)
        if cls.kind == "None" { return false }
        Int i = 0
        while i < cls.kids.length() {
            AstNode k = cls.kids.get(i)
            if k.kind == "Implements" && self.protocolIsOrExtends(k.text, target) {
                return true
            }
            i = i + 1
        }
        String base = self.baseNameOf(cls)
        if base != "" { return self.classImplementsProtocol(base, target) }
        return false
    }

    Bool classDerivesFrom(String className, String target) {
        if className == target { return true }
        AstNode cls = self.classByName(className)
        if cls.kind == "None" { return false }
        String base = self.baseNameOf(cls)
        if base == "" { return false }
        return self.classDerivesFrom(base, target)
    }

    List<String> isMatchingClasses(String target) {
        List<String> result = []
        Bool wantClass = self.isSourceClass(target)
        Bool wantProtocol = self.isProtocol(target)
        if !wantClass && !wantProtocol { return result }
        Int i = 0
        while i < self.program.kids.length() {
            AstNode n = self.program.kids.get(i)
            if n.kind == "Class" {
                if wantClass && self.classDerivesFrom(n.text, target) {
                    result.push(n.text)
                }
                if wantProtocol && self.classImplementsProtocol(n.text, target) {
                    result.push(n.text)
                }
            }
            i = i + 1
        }
        return result
    }

    String baseNameOf(AstNode cls) {
        Int i = 0
        while i < cls.kids.length() {
            if cls.kids.get(i).kind == "Base" {
                return cls.kids.get(i).text
            }
            i = i + 1
        }
        return ""
    }

    AstNode classByName(String name) {
        Int i = 0
        while i < self.program.kids.length() {
            AstNode n = self.program.kids.get(i)
            if n.kind == "Class" && n.text == name {
                return n
            }
            i = i + 1
        }
        return new AstNode("None", "", 1, 1)
    }

    Bool hasSuperDeinitCall(AstNode n) {
        if n.kind == "Call" && n.text == "super.deinit" {
            return true
        }
        Int i = 0
        while i < n.kids.length() {
            if self.hasSuperDeinitCall(n.kids.get(i)) {
                return true
            }
            i = i + 1
        }
        return false
    }

    Void deinitMethod(AstNode d, String cn) {
        self.curClass = cn
        self.curRet = "Unit"
        self.emit("static void xn_Cls_" + cn + "_deinit(void *payload) {")
        self.emit("  xn_Cls_" + cn + " *self = (xn_Cls_" + cn + " *)payload;")
        self.popTo(0)
        self.addVar(cn, "self")
        Int i = 0
        while i < d.kids.length() {
            AstNode k = d.kids.get(i)
            if k.kind == "Block" {
                self.blockBody(k, "  ")
            }
            i = i + 1
        }
        self.popTo(0)
        AstNode cur = self.classByName(cn)
        String base = self.baseNameOf(cur)
        if base != "" {
            AstNode bc = self.classByName(base)
            if bc.kind != "None" && self.deinitOf(bc).kind != "None" && !self.hasSuperDeinitCall(d) {
                self.emit("  xn_Cls_" + base + "_deinit(payload);")
            }
        }
        self.curClass = ""
        self.curRet = "Int"
        self.emit("}")
        self.emit("")
    }

    Void genClass(AstNode cls, Bool declOnly) {
        String cn = cls.text
        AstNode dinit = self.deinitOf(cls)
        if declOnly {
            if dinit.kind != "None" {
                self.emit("static void xn_Cls_" + cn + "_deinit(void *payload);")
            }
            self.emit("struct xn_Cls_" + cn + " {")
            self.emit("  rt_header hdr;")
            Int i = 0
            while i < cls.kids.length() {
                AstNode k = cls.kids.get(i)
                if k.kind == "Field" {
                    List<String> parts = k.text.split(" ")
                    if parts.length() >= 2 {
                        self.emit("  " + self.ctype(parts.get(0)) + " " + parts.get(1) + ";")
                    }
                }
                i = i + 1
            }
            self.emit("};")
            self.emit("")
            String deinitPtr = "NULL"
            if dinit.kind != "None" {
                deinitPtr = "xn_Cls_" + cn + "_deinit"
            }
            self.emit("static const rt_type RT_TYPE_XN_" + cn + " = { \"" + cn + "\", sizeof(xn_Cls_" + cn + "), " + deinitPtr + ", NULL };")
            self.emit("")
            return
        }
        List<AstNode> ctors = self.ctorsOf(cls)
        if ctors.length() == 0 {
            ctors.push(new AstNode("None", "", cls.line, cls.col))
        }
        Int ctorIndex = 0
        while ctorIndex < ctors.length() {
            AstNode ctor = ctors.get(ctorIndex)
            String suffix = ""
            if ctorIndex > 0 {
                suffix = "_" + str(self.paramsOf(ctor).length())
            }
                String csig = "static xn_Cls_" + cn + " *xn_Cls_" + cn + "_new" + suffix + "("
            List<AstNode> cps = self.paramsOf(ctor)
            if cps.length() == 0 {
                csig = csig + "void"
            } else {
                Int ci = 0
                while ci < cps.length() {
                    if ci > 0 {
                        csig = csig + ", "
                    }
                    List<String> cpp = cps.get(ci).text.split(" ")
                    if cpp.length() >= 2 {
                        csig = csig + self.ctype(cpp.get(0)) + " " + cpp.get(1)
                    }
                    ci = ci + 1
                }
            }
            self.emit(csig + ") {")
            self.emit("  xn_Cls_" + cn + " *xn_obj = (xn_Cls_" + cn + " *)rt_gc_new(&RT_TYPE_XN_" + cn + ");")
            self.emit("  memset((char *)xn_obj + sizeof(rt_header), 0, sizeof(xn_Cls_" + cn + ") - sizeof(rt_header));")
            self.curClass = cn
            Int i = 0
            while i < cls.kids.length() {
                AstNode k = cls.kids.get(i)
                if k.kind == "Field" {
                    List<String> parts = k.text.split(" ")
                    if parts.length() >= 2 {
                        String ty = parts.get(0)
                        String fn = parts.get(1)
                        String init = "0"
                        if ty == "String" {
                            init = "rt_string_from_c(\"\")"
                        }
                        if self.isFunctionType(ty) {
                            init = "(xn_closure){0, 0}"
                        }
                        if self.isArray(ty) {
                            init = self.arrayNew(ty, 4)
                        }
                        if k.kids.length() > 0 {
                            if self.isArray(ty) && k.kids.get(0).kind == "ArrayLit" {
                                AstNode lit = k.kids.get(0)
                                init = self.arrayNew(ty, lit.kids.length())
                            } else {
                                init = self.expr(k.kids.get(0))
                            }
                        }
                        self.emit("  xn_obj->" + fn + " = " + init + ";")
                    }
                }
                i = i + 1
            }
            if ctor.kind == "Ctor" {
                self.curClass = cn
                self.emit("  xn_Cls_" + cn + " *self = xn_obj;")
                self.popTo(0)
                self.addVar(cn, "self")
                Int pi = 0
                while pi < cps.length() {
                    List<String> cpp = cps.get(pi).text.split(" ")
                    if cpp.length() >= 2 {
                        self.addVar(cpp.get(0), cpp.get(1))
                    }
                    pi = pi + 1
                }
                Int bi = 0
                while bi < ctor.kids.length() {
                    AstNode ck = ctor.kids.get(bi)
                    if ck.kind == "Block" {
                        self.blockBody(ck, "  ")
                    }
                    bi = bi + 1
                }
                self.popTo(0)
            }
            self.curClass = ""
            self.emit("  return xn_obj;")
            self.emit("}")
            self.emit("")
            ctorIndex = ctorIndex + 1
        }
        Int i = 0
        while i < cls.kids.length() {
            AstNode k = cls.kids.get(i)
            if k.kind == "Method" {
                self.emit(self.methodSig(k, cn) + ";")
            }
            i = i + 1
        }
        self.emit("")
        i = 0
        while i < cls.kids.length() {
            AstNode k = cls.kids.get(i)
            if k.kind == "Method" {
                self.method(k, cn)
            }
            i = i + 1
        }
        if dinit.kind != "None" {
            self.deinitMethod(dinit, cn)
        }
    }

    String funcProto(AstNode fn) {
        String ret = self.ctype(self.retNode(fn).text)
        String sig = "static " + ret + " xn_" + fn.text + "("
        List<AstNode> ps = self.paramsOf(fn)
        if ps.length() == 0 {
            sig = sig + "void"
        } else {
            Int i = 0
            while i < ps.length() {
                if i > 0 {
                    sig = sig + ", "
                }
                List<String> parts = ps.get(i).text.split(" ")
                if parts.length() >= 2 {
                    sig = sig + self.ctype(parts.get(0)) + " " + parts.get(1)
                }
                i = i + 1
            }
        }
        return sig + ");"
    }

    Void func(AstNode fn) {
        String name = fn.text
        String ret = self.ctype(self.retNode(fn).text)
        String sig = "static " + ret + " xn_" + name + "("
        List<AstNode> ps = self.paramsOf(fn)
        if ps.length() == 0 {
            sig = sig + "void"
        } else {
            Int i = 0
            while i < ps.length() {
                if i > 0 {
                    sig = sig + ", "
                }
                List<String> parts = ps.get(i).text.split(" ")
                if parts.length() < 2 {
                    self.fail("malformed parameter")
                    return
                }
                sig = sig + self.ctype(parts.get(0)) + " " + parts.get(1)
                i = i + 1
            }
        }
        sig = sig + ") {"
        self.emit(sig)
        self.curRet = self.retNode(fn).text
        self.popTo(0)
        Int pi = 0
        while pi < ps.length() {
            List<String> pps = ps.get(pi).text.split(" ")
            if pps.length() >= 2 {
                self.addVar(pps.get(0), pps.get(1))
            }
            pi = pi + 1
        }
        Int i = 0
        while i < fn.kids.length() {
            AstNode k = fn.kids.get(i)
            if k.kind == "Block" {
                self.blockBody(k, "  ")
            }
            i = i + 1
        }
        self.emit("}")
        self.emit("")
    }

    // ---------- B2.3：Runtime 注解静态注册表发射 ----------

    String annotationPackageName() {
        Int i = 0
        while i < self.program.kids.length() {
            AstNode n = self.program.kids.get(i)
            if n.kind == "Package" {
                return n.text
            }
            i = i + 1
        }
        return ""
    }

    String annotationQualifiedFor(String name, String ownerPkg) {
        if name.indexOf(".") >= 0 { return name }
        AstNode d = self.annotationFindDeclFor(name, ownerPkg)
        if d.kind == "None" {
            if ownerPkg == "" { return name }
            return ownerPkg + "." + name
        }
        String pkg = declPackageOf(d)
        if pkg == "" { return name }
        return pkg + "." + name
    }

    String annotationQualified(String name) {
        if name.indexOf(".") >= 0 { return name }
        return self.annotationQualifiedFor(name, rootPackageName)
    }

    String typeTextOf(AstNode n) {
        if n.kind == "Ret" { return n.text }
        if n.kind == "Method" || n.kind == "Func" || n.kind == "Sig" { return self.retNode(n).text }
        List<String> parts = n.text.split(" ")
        if parts.length() >= 1 { return parts.get(0) }
        return n.text
    }

    Bool knownTypeName(String ty) {
        if self.isClass(ty) { return true }
        Int i = 0
        while i < self.program.kids.length() {
            AstNode n = self.program.kids.get(i)
            if (n.kind == "Enum" || n.kind == "Protocol") && n.text == ty { return true }
            i = i + 1
        }
        return false
    }

    String qualifiedTypeName(String ty, String ownerPkg) {
        if ty == "" || ty.indexOf(".") >= 0 { return ty }
        if self.knownTypeName(ty) && ownerPkg != "" { return ownerPkg + "." + ty }
        return ty
    }

    Void collectTypeUses(AstNode node, String targetName, String ownerPkg,
                         List<AnnotationUseMeta> out) {
        String typeName = self.qualifiedTypeName(self.typeTextOf(node), ownerPkg)
        Int i = 0
        while i < node.typeAnnotations.length() {
            AstNode use = node.typeAnnotations.get(i)
            String useName = use.text
            if use.resolvedAnnotationName != "" { useName = use.resolvedAnnotationName }
            AstNode decl = self.annotationFindDeclFor(useName, ownerPkg)
            if decl.kind != "None" && self.annotationRetention(decl) == "Runtime" {
                out.push(new AnnotationUseMeta(use, decl, typeName, "TypeUse", targetName, i + 1))
            }
            i = i + 1
        }
    }

    Void collectTypeUseLocals(AstNode n, String methodOwner, String ownerPkg,
                              List<AnnotationUseMeta> out) {
        if n.kind == "Local" && n.typeAnnotations.length() > 0 {
            List<String> parts = n.text.split(" ")
            if parts.length() >= 2 {
                self.collectTypeUses(n, methodOwner + "#local:" + parts.get(1), ownerPkg, out)
            }
        }
        Int i = 0
        while i < n.kids.length() {
            self.collectTypeUseLocals(n.kids.get(i), methodOwner, ownerPkg, out)
            i = i + 1
        }
    }

    String annotationStringText(AstNode n) {
        if n.kind != "String" {
            return ""
        }
        String raw = n.text
        if raw.length() >= 2 {
            if raw.substring(0, 1) == "\"" && raw.substring(raw.length() - 1, 1) == "\"" {
                return raw.substring(1, raw.length() - 2)
            }
        }
        return raw
    }

    String annotationPath(AstNode n) {
        if n.kind == "Name" {
            return n.text
        }
        if n.kind == "Member" && n.kids.length() > 0 {
            String b = self.annotationPath(n.kids.get(0))
            if b == "" {
                return n.text
            }
            return b + "." + n.text
        }
        if n.kind == "String" {
            return self.annotationStringText(n)
        }
        return ""
    }

    String annotationLastSegment(String path) {
        Int i = path.length() - 1
        while i >= 0 {
            if path.substring(i, 1) == "." {
                return path.substring(i + 1, path.length() - i - 1)
            }
            i = i - 1
        }
        return path
    }

    AstNode annotationFindDeclFor(String name, String ownerPkg) {
        String simple = name
        String exactPkg = ""
        Int dot = name.length() - 1
        while dot >= 0 {
            if name.substring(dot, 1) == "." { exactPkg = name.substring(0, dot); simple = name.substring(dot + 1, name.length() - dot - 1); break }
            dot = dot - 1
        }
        if exactPkg != "" {
            Int i = 0
            while i < self.program.kids.length() {
                AstNode n = self.program.kids.get(i)
                if n.kind == "AnnotationDecl" && n.text == simple && declPackageOf(n) == exactPkg { return n }
                i = i + 1
            }
            return new AstNode("None", "", 1, 1)
        }
        Int i = 0
        while i < self.program.kids.length() {
            AstNode n = self.program.kids.get(i)
            if n.kind == "AnnotationDecl" && n.text == simple && declPackageOf(n) == ownerPkg { return n }
            i = i + 1
        }
        i = 0
        while i < unitImportOwners.length() {
            if unitImportOwners.get(i) == ownerPkg {
                Int j = 0
                while j < self.program.kids.length() {
                    AstNode n = self.program.kids.get(j)
                    if n.kind == "AnnotationDecl" && n.text == simple && declPackageOf(n) == unitImportPkgs.get(i) { return n }
                    j = j + 1
                }
            }
            i = i + 1
        }
        AstNode found = new AstNode("None", "", 1, 1)
        Int hits = 0
        i = 0
        while i < self.program.kids.length() {
            AstNode n = self.program.kids.get(i)
            if n.kind == "AnnotationDecl" && n.text == simple { found = n; hits = hits + 1 }
            i = i + 1
        }
        if hits == 1 { return found }
        return new AstNode("None", "", 1, 1)
    }

    String annotationRetention(AstNode decl) {
        String retention = "Binary"
        Int i = 0
        while i < decl.annotations.length() {
            AstNode use = decl.annotations.get(i)
            if use.text == "Retention" && use.kids.length() > 0 {
                AstNode arg = use.kids.get(0)
                if arg.kids.length() > 0 {
                    String p = self.annotationPath(arg.kids.get(0))
                    if p != "" {
                        retention = p
                    }
                }
            }
            i = i + 1
        }
        return retention
    }

    List<AstNode> annotationFields(AstNode decl) {
        List<AstNode> fields = []
        Int i = 0
        while i < decl.kids.length() {
            AstNode f = decl.kids.get(i)
            if f.kind == "AnnotationField" {
                fields.push(f)
            }
            i = i + 1
        }
        return fields
    }

    String annotationFieldType(AstNode f) {
        List<String> parts = f.text.split(" ")
        if parts.length() >= 2 {
            return parts.get(0)
        }
        return ""
    }

    String annotationFieldName(AstNode f) {
        List<String> parts = f.text.split(" ")
        if parts.length() >= 2 {
            return parts.get(1)
        }
        return ""
    }

    String annotationParamTypes(AstNode fn) {
        String result = ""
        List<AstNode> ps = self.paramsOf(fn)
        Int i = 0
        while i < ps.length() {
            List<String> parts = ps.get(i).text.split(" ")
            if parts.length() >= 2 {
                if result != "" {
                    result = result + ","
                }
                result = result + parts.get(0)
            }
            i = i + 1
        }
        return result
    }

    Void collectAnnotationUses(AstNode node, String target, String targetName,
                               List<AnnotationUseMeta> out) {
        Int i = 0
        while i < node.annotations.length() {
            AstNode use = node.annotations.get(i)
            String useName = use.text
            if use.resolvedAnnotationName != "" { useName = use.resolvedAnnotationName }
            AstNode decl = self.annotationFindDeclFor(useName, declPackageOf(node))
            if decl.kind != "None" && self.annotationRetention(decl) == "Runtime" {
                Int repeat = 1
                Int j = 0
                while j < i {
                    if node.annotations.get(j).text == use.text {
                        repeat = repeat + 1
                    }
                    j = j + 1
                }
                out.push(new AnnotationUseMeta(
                    use,
                    decl,
                    self.annotationQualifiedFor(useName, declPackageOf(node)),
                    target,
                    targetName,
                    repeat
                ))
            }
            i = i + 1
        }
    }

    Void collectAnnotationParams(AstNode fn, String memberTarget,
                                 List<AnnotationUseMeta> out) {
        List<AstNode> ps = self.paramsOf(fn)
        Int i = 0
        while i < ps.length() {
            self.collectAnnotationUses(ps.get(i), "Parameter", memberTarget + "#" + str(i), out)
            i = i + 1
        }
    }

    Void collectAnnotationClass(AstNode cls, List<AnnotationUseMeta> out) {
        String owner = self.annotationQualifiedFor(cls.text, declPackageOf(cls))
        self.collectAnnotationUses(cls, "Type", owner, out)
        Int i = 0
        while i < cls.kids.length() {
            AstNode k = cls.kids.get(i)
            if k.kind == "TypeParams" {
                Int j = 0
                while j < k.kids.length() {
                    AstNode tp = k.kids.get(j)
                    if tp.kind == "TypeParam" {
                        self.collectAnnotationUses(tp, "TypeParameter", owner + "#" + tp.text, out)
                    }
                    j = j + 1
                }
            }
            if k.kind == "Ctor" {
                String tn = owner + "#<init>(" + self.annotationParamTypes(k) + ")"
                self.collectAnnotationUses(k, "Constructor", tn, out)
                self.collectAnnotationParams(k, tn, out)
                List<AstNode> cps = self.paramsOf(k)
                Int cpi = 0
                while cpi < cps.length() {
                    self.collectTypeUses(cps.get(cpi), tn + "#" + str(cpi), declPackageOf(cls), out)
                    cpi = cpi + 1
                }
                self.collectTypeUseLocals(k, tn, declPackageOf(cls), out)
            }
            if k.kind == "Method" {
                String tn = owner + "#" + k.text + "(" + self.annotationParamTypes(k) + ")"
                self.collectAnnotationUses(k, "Method", tn, out)
                self.collectAnnotationParams(k, tn, out)
                self.collectTypeUses(k, tn + "#return", declPackageOf(cls), out)
                List<AstNode> mps = self.paramsOf(k)
                Int mpi = 0
                while mpi < mps.length() {
                    self.collectTypeUses(mps.get(mpi), tn + "#" + str(mpi), declPackageOf(cls), out)
                    mpi = mpi + 1
                }
                self.collectTypeUseLocals(k, tn, declPackageOf(cls), out)
            }
            if k.kind == "Deinit" {
                self.collectAnnotationUses(k, "Deinit", owner + "#deinit()", out)
            }
            if k.kind == "Field" {
                List<String> parts = k.text.split(" ")
                if parts.length() >= 2 {
                    self.collectAnnotationUses(k, "Field", owner + "#" + parts.get(1), out)
                    self.collectTypeUses(k, owner + "#" + parts.get(1), declPackageOf(cls), out)
                }
            }
            i = i + 1
        }
    }

    List<AnnotationUseMeta> collectGeneratedAnnotations() {
        List<AnnotationUseMeta> out = []
        String pkg = self.annotationPackageName()
        Int i = 0
        while i < self.program.kids.length() {
            AstNode n = self.program.kids.get(i)
            if n.kind == "Package" {
                self.collectAnnotationUses(n, "Package", n.text, out)
            }
            if n.kind == "AnnotationDecl" {
                String full = self.annotationQualifiedFor(n.text, declPackageOf(n))
                self.collectAnnotationUses(n, "Annotation", full, out)
            }
            if n.kind == "Class" || n.kind == "Struct" {
                self.collectAnnotationClass(n, out)
            }
            if n.kind == "Enum" {
                String owner = self.annotationQualifiedFor(n.text, declPackageOf(n))
                self.collectAnnotationUses(n, "Type", owner, out)
                Int e = 0
                while e < n.kids.length() {
                    AstNode item = n.kids.get(e)
                    if item.kind == "EnumItem" {
                        self.collectAnnotationUses(item, "EnumItem", owner + "#" + item.text, out)
                    }
                    e = e + 1
                }
            }
            if n.kind == "Protocol" {
                String owner = self.annotationQualifiedFor(n.text, declPackageOf(n))
                self.collectAnnotationUses(n, "Type", owner, out)
                Int p = 0
                while p < n.kids.length() {
                    AstNode sig = n.kids.get(p)
                    if sig.kind == "Sig" {
                        String tn = owner + "#" + sig.text + "(" + self.annotationParamTypes(sig) + ")"
                        self.collectAnnotationUses(sig, "Method", tn, out)
                        self.collectAnnotationParams(sig, tn, out)
                    }
                    p = p + 1
                }
            }
            if n.kind == "Func" {
                String owner = pkg
                String tn = owner + "#" + n.text + "(" + self.annotationParamTypes(n) + ")"
                self.collectAnnotationUses(n, "Method", tn, out)
                self.collectAnnotationParams(n, tn, out)
                self.collectTypeUses(n, tn + "#return", pkg, out)
                List<AstNode> fps = self.paramsOf(n)
                Int fpi = 0
                while fpi < fps.length() {
                    self.collectTypeUses(fps.get(fpi), tn + "#" + str(fpi), pkg, out)
                    fpi = fpi + 1
                }
                self.collectTypeUseLocals(n, tn, pkg, out)
            }
            if n.kind == "TopField" {
                List<String> parts = n.text.split(" ")
                if parts.length() >= 2 {
                    self.collectAnnotationUses(n, "Field", pkg + "#" + parts.get(1), out)
                }
            }
            i = i + 1
        }
        return out
    }

    String annotationNumberText(AstNode n) {
        if n.kind == "Int" || n.kind == "Double" {
            return n.text
        }
        if n.kind == "Unary" && n.kids.length() > 0 {
            return n.text + self.annotationNumberText(n.kids.get(0))
        }
        return "0"
    }

    String emitAnnotationValue(AstNode n, String expected, String indent) {
        if expected.length() > 2 && expected.substring(expected.length() - 2, 2) == "[]" {
            String elementType = expected.substring(0, expected.length() - 2)
            String items = self.temp()
            self.emit(indent + "xn_arr_o *" + items + " = xn_arr_o_new(" + str(n.kids.length()) + ");")
            Int i = 0
            while i < n.kids.length() {
                String item = self.emitAnnotationValue(n.kids.get(i), elementType, indent)
                self.emit(indent + "xn_arr_o_push(" + items + ", (void *)" + item + ");")
                i = i + 1
            }
            String arrayValue = self.temp()
            self.emit(indent + "xn_Cls_AnnotationValue *" + arrayValue +
                " = xn_Cls_AnnotationValue_ofArray(" + items + ");")
            return arrayValue
        }
        AstNode nestedDecl = self.annotationFindDeclFor(expected, rootPackageName)
        if nestedDecl.kind != "None" && n.kind == "AnnotationUse" {
            String info = self.emitAnnotationInfo(
                n,
                nestedDecl,
                self.annotationQualified(expected),
                "Annotation",
                self.annotationQualified(expected),
                1,
                indent
            )
            String nestedValue = self.temp()
            self.emit(indent + "xn_Cls_AnnotationValue *" + nestedValue +
                " = xn_Cls_AnnotationValue_ofAnnotation(" + info + ");")
            return nestedValue
        }
        String value = self.temp()
        if expected == "Type" || expected == "TypeRef" {
            String name = self.annotationPath(n)
            if name == "" {
                name = self.annotationStringText(n)
            }
            if name == "" {
                name = expected
            }
            if name.indexOf(".") < 0 && name != "void" {
                name = self.annotationQualified(name)
            }
            self.emit(indent + "xn_Cls_AnnotationValue *" + value +
                " = xn_Cls_AnnotationValue_ofType(rt_string_from_c(" + cStringLiteral(name) + "));")
            return value
        }
        if self.isEnumName(expected) {
            String path = self.annotationPath(n)
            String item = self.annotationLastSegment(path)
            String enumName = self.annotationQualified(expected)
            self.emit(indent + "xn_Cls_AnnotationValue *" + value +
                " = xn_Cls_AnnotationValue_ofEnum(rt_string_from_c(" + cStringLiteral(enumName) + "), rt_string_from_c(" + cStringLiteral(item) + "));")
            return value
        }
        if n.kind == "Bool" {
            String boolValue = "0"
            if n.text == "true" {
                boolValue = "1"
            }
            self.emit(indent + "xn_Cls_AnnotationValue *" + value +
                " = xn_Cls_AnnotationValue_ofBool(" + boolValue + ");")
            return value
        }
        if n.kind == "String" {
            self.emit(indent + "xn_Cls_AnnotationValue *" + value +
                " = xn_Cls_AnnotationValue_ofString(rt_string_from_c(" + canonicalStringLiteral(n.text) + "));")
            return value
        }
        if n.kind == "Char" {
            self.emit(indent + "xn_Cls_AnnotationValue *" + value +
                " = xn_Cls_AnnotationValue_ofChar((int32_t)(" + n.text + "));")
            return value
        }
        if n.kind == "Int" || n.kind == "Double" ||
           (n.kind == "Unary" && n.kids.length() > 0 && (n.kids.get(0).kind == "Int" || n.kids.get(0).kind == "Double")) {
            String number = self.annotationNumberText(n)
            if expected == "Long" {
                self.emit(indent + "xn_Cls_AnnotationValue *" + value +
                    " = xn_Cls_AnnotationValue_ofLong((int64_t)(" + number + "));")
            } else if expected == "Float" {
                self.emit(indent + "xn_Cls_AnnotationValue *" + value +
                    " = xn_Cls_AnnotationValue_ofFloat((double)(" + number + "));")
            } else if expected == "Double" {
                self.emit(indent + "xn_Cls_AnnotationValue *" + value +
                    " = xn_Cls_AnnotationValue_ofDouble((double)(" + number + "));")
            } else {
                self.emit(indent + "xn_Cls_AnnotationValue *" + value +
                    " = xn_Cls_AnnotationValue_ofInt((int64_t)(" + number + "));")
            }
            return value
        }
        self.emit(indent + "xn_Cls_AnnotationValue *" + value +
            " = xn_Cls_AnnotationValue_nullValue();")
        return value
    }

    String emitAnnotationInfo(AstNode use, AstNode decl, String typeName, String target,
                              String targetName, Int repeatIndex, String indent) {
        List<AstNode> fields = self.annotationFields(decl)
        String values = self.temp()
        self.emit(indent + "xn_map_g *" + values + " = xn_map_g_new(" + str(fields.length()) + ", 1, 0);")
        Int i = 0
        while i < fields.length() {
            AstNode field = fields.get(i)
            AstNode value = new AstNode("None", "", 1, 1)
            if i < use.kids.length() && use.kids.get(i).kids.length() > 0 {
                value = use.kids.get(i).kids.get(0)
            } else if field.kids.length() > 0 {
                value = field.kids.get(0)
            }
            if value.kind != "None" {
                String name = self.annotationFieldName(field)
                String type = self.annotationFieldType(field)
                String emitted = self.emitAnnotationValue(value, type, indent)
                self.emit(indent + "xn_map_g_put_replaced(" + values +
                    ", rt_string_from_c(" + cStringLiteral(name) + "), (void *)" + emitted + ");")
            }
            i = i + 1
        }
        String info = self.temp()
        self.emit(indent + "xn_Cls_AnnotationInfo *" + info +
            " = xn_Cls_AnnotationInfo_new(rt_string_from_c(" +
            cStringLiteral(typeName) + "), xn_enum_AnnotationTarget_" +
            target + ", rt_string_from_c(" + cStringLiteral(targetName) + "), " +
            values + ", " + str(repeatIndex) + ");")
        return info
    }

    Void emitAnnotationRegistry() {
        if !self.isClass("AnnotationValue") || !self.isClass("AnnotationInfo") ||
           !self.isClass("AnnotationRegistry") || !self.isEnumName("AnnotationTarget") {
            return
        }
        List<AnnotationUseMeta> uses = self.collectGeneratedAnnotations()
        self.emit("static xn_Cls_AnnotationRegistry *xn_generated_annotation_registry = NULL;")
        self.emit("static int64_t xn_xdkAnnotationRegistryVersion(void) { return 2; }")
        self.emit("static xn_Cls_AnnotationRegistry *xn_xdkAnnotationRegistry(void) {")
        self.emit("  if (xn_generated_annotation_registry == NULL) {")
        self.emit("    xn_arr_o *items = xn_arr_o_new(" + str(uses.length()) + ");")
        Int i = 0
        while i < uses.length() {
            AnnotationUseMeta use = uses.get(i)
            String info = self.emitAnnotationInfo(
                use.use,
                use.decl,
                use.typeName,
                use.target,
                use.targetName,
                use.repeatIndex,
                "    "
            )
            self.emit("    xn_arr_o_push(items, (void *)" + info + ");")
            i = i + 1
        }
        List<BuiltinDescriptor> declarations = builtinDescriptors()
        self.emit("    xn_arr_o *declarations = xn_arr_o_new(" + str(declarations.length()) + ");")
        Int declarationIndex = 0
        while declarationIndex < declarations.length() {
            BuiltinDescriptor descriptor = declarations.get(declarationIndex)
            String prefix = "    decl" + str(declarationIndex)
            self.emit("    xn_arr_s *" + prefix + "Targets = xn_arr_s_new(" + str(descriptor.targets.length()) + ");")
            Int targetIndex = 0
            while targetIndex < descriptor.targets.length() {
                self.emit("    xn_arr_s_push(" + prefix + "Targets, rt_string_from_c(" + cStringLiteral(descriptor.targets.get(targetIndex)) + "));")
                targetIndex = targetIndex + 1
            }
            self.emit("    xn_arr_s *" + prefix + "Params = xn_arr_s_new(0);")
            self.emit("    xn_arr_o_push(declarations, (void *)xn_Cls_AnnotationDeclaration_builtin(rt_string_from_c(" + cStringLiteral(descriptor.name) + "), " + prefix + "Targets, rt_string_from_c(" + cStringLiteral(descriptor.retention) + "), " + prefix + "Params));")
            declarationIndex = declarationIndex + 1
        }
        self.emit("    xn_generated_annotation_registry = xn_Cls_AnnotationRegistry_fromDeclarations(items, declarations);")
        self.emit("  }")
        self.emit("  return xn_generated_annotation_registry;")
        self.emit("}")
        self.emit("")
    }

    Void gen() {
        Int lci = 0
        while lci < self.program.kids.length() {
            self.collectLambdas(self.program.kids.get(lci), "")
            lci = lci + 1
        }
        self.collectGenericTypes(self.program)
        self.emit("#include \"rt.h\"")
        self.emit("#include \"rt_gc.h\"")
        self.emit("#include \"xrt.h\"")
        self.emit("#include <stdint.h>")
        self.emit("#include <stdio.h>")
        self.emit("#include <stdlib.h>")
        self.emit("#include <unistd.h>")
        self.emit("#include <string.h>")
        self.emit("")
        self.emit("typedef struct { void *env; void *fn; } xn_closure;")
        self.emit("")
        self.emit("static int64_t xn_int_wrap(int64_t value) { return (int64_t)(int32_t)value; }")
        self.emit("static int64_t xn_int_shl(int64_t value, int64_t bitCount) { if (bitCount < 0 || bitCount >= 32) { rt_fatal(\"shift count out of range\"); } return (int64_t)((uint32_t)value << (uint32_t)bitCount); }")
        self.emit("static int64_t xn_int_shr(int64_t value, int64_t bitCount) { if (bitCount < 0 || bitCount >= 32) { rt_fatal(\"shift count out of range\"); } return (int64_t)((int32_t)value >> (int32_t)bitCount); }")
        self.emit("static int64_t xn_long_shl(int64_t value, int64_t bitCount) { if (bitCount < 0 || bitCount >= 64) { rt_fatal(\"shift count out of range\"); } return (int64_t)((uint64_t)value << (uint64_t)bitCount); }")
        self.emit("static int64_t xn_long_shr(int64_t value, int64_t bitCount) { if (bitCount < 0 || bitCount >= 64) { rt_fatal(\"shift count out of range\"); } return (int64_t)((int64_t)value >> (int64_t)bitCount); }")
        self.emit("static void xn_print_int(int64_t v) { printf(\"%lld\\n\", (long long)xn_int_wrap(v)); }")
        self.emit("static void xn_print_bool(int v) { printf(v ? \"true\\n\" : \"false\\n\"); }")
        self.emit("static void xn_print_double(double v) { printf(\"%g\\n\", v); }")
        self.emit("static void xn_print_str(rt_string *s) { printf(\"%.*s\\n\", (int)s->len, s->bytes); }")
        self.emit("static rt_string *xn_str_int(int64_t v) { char buf[32]; snprintf(buf, sizeof(buf), \"%lld\", (long long)xn_int_wrap(v)); return rt_string_from_c(buf); }")
        self.emit("static rt_string *xn_str_long(int64_t v) { char buf[32]; snprintf(buf, sizeof(buf), \"%lld\", (long long)v); return rt_string_from_c(buf); }")
        self.emit("static void xn_print_long(int64_t v) { printf(\"%lld\\n\", (long long)v); }")
        self.emit("static __int128 xn_int128_from_dec(const char *s) { unsigned __int128 u = 0; int neg = 0; if (*s == '-') { neg = 1; s++; } while (*s >= '0' && *s <= '9') { u = u * 10 + (unsigned __int128)(*s - '0'); s++; } return neg ? -(__int128)u : (__int128)u; }")
        self.emit("static void xn_print_int128(__int128 v) { char buf[64]; int n = 0; unsigned __int128 u; if (v < 0) { putchar('-'); u = (unsigned __int128)(-(v + 1)) + 1; } else { u = (unsigned __int128)v; } do { buf[n++] = (char)('0' + (int)(u % 10)); u /= 10; } while (u != 0); while (n > 0) { putchar(buf[--n]); } putchar('\\n'); }")
        self.emit("static rt_string *xn_str_int128(__int128 v) { char buf[64]; int n = 0; unsigned __int128 u; if (v < 0) { buf[n++] = '-'; u = (unsigned __int128)(-(v + 1)) + 1; } else { u = (unsigned __int128)v; } int start = n; do { buf[n++] = (char)('0' + (int)(u % 10)); u /= 10; } while (u != 0); for (int i = start, j = n - 1; i < j; i++, j--) { char t = buf[i]; buf[i] = buf[j]; buf[j] = t; } buf[n] = 0; return rt_string_from_c(buf); }")
        self.emit("static rt_string *xn_str_double(double v) { char buf[64]; snprintf(buf, sizeof(buf), \"%g\", v); return rt_string_from_c(buf); }")
        self.emit("static rt_string *xn_str_bool(int v) { return rt_string_from_c(v ? \"true\" : \"false\"); }")
        self.emit("static rt_string *xn_bytes_to_string(xrt_bytes_obj *buffer) { return rt_string_new((const char *)xrt_bytes_data(buffer), (size_t)xrt_bytes_len(buffer)); }")
        self.emit("static rt_string *xn_str_char(int32_t cp) { char b[5]; int n = 0; if (cp < 0) { cp = 0xFFFD; } if (cp < 0x80) { b[n++] = (char)cp; } else if (cp < 0x800) { b[n++] = (char)(0xC0 | (cp >> 6)); b[n++] = (char)(0x80 | (cp & 0x3F)); } else if (cp < 0x10000) { b[n++] = (char)(0xE0 | (cp >> 12)); b[n++] = (char)(0x80 | ((cp >> 6) & 0x3F)); b[n++] = (char)(0x80 | (cp & 0x3F)); } else { b[n++] = (char)(0xF0 | (cp >> 18)); b[n++] = (char)(0x80 | ((cp >> 12) & 0x3F)); b[n++] = (char)(0x80 | ((cp >> 6) & 0x3F)); b[n++] = (char)(0x80 | (cp & 0x3F)); } b[n] = 0; return rt_string_from_c(b); }")
        self.emit("static rt_string *xn_str_substr(rt_string *s, int64_t start, int64_t n) { if (start < 0) { start = 0; } if (n < 0) { n = 0; } if ((size_t)start > s->len) { start = (int64_t)s->len; } if ((size_t)(start + n) > s->len) { n = (int64_t)s->len - start; } rt_string *out = rt_string_alloc((size_t)n); if (n > 0) { memcpy(out->bytes, s->bytes + start, (size_t)n); } out->bytes[n] = 0; return out; }")
        self.emit("static int64_t xn_str_indexof(rt_string *s, rt_string *sub) { if (sub->len == 0) { return 0; } if (sub->len > s->len) { return -1; } for (size_t i = 0; i + sub->len <= s->len; i++) { if (memcmp(s->bytes + i, sub->bytes, sub->len) == 0) { return (int64_t)i; } } return -1; }")
        self.emit("static int xn_str_eq(rt_string *a, rt_string *b) { return (a->len == b->len && memcmp(a->bytes, b->bytes, a->len) == 0) ? 1 : 0; }")
        self.emit("static rt_string *xn_concat(rt_string *a, rt_string *b) { size_t n = a->len + b->len; rt_string *r = rt_string_alloc(n); memcpy(r->bytes, a->bytes, a->len); memcpy(r->bytes + a->len, b->bytes, b->len); r->bytes[n] = 0; return r; }")
        self.emit("")
        self.emit("typedef struct { rt_header hdr; size_t len; size_t cap; int64_t *data; } xn_arr_i;")
        self.emit("static const rt_type RT_TYPE_XN_ARR_I = { \"List\", sizeof(xn_arr_i), NULL, NULL };")
        self.emit("static xn_arr_i *xn_arr_i_new(size_t cap) { xn_arr_i *a = (xn_arr_i *)rt_gc_new(&RT_TYPE_XN_ARR_I); memset((char *)a + sizeof(rt_header), 0, sizeof(xn_arr_i) - sizeof(rt_header)); a->cap = cap ? cap : 4; a->data = (int64_t *)malloc(sizeof(int64_t) * a->cap); if (a->data == NULL) { abort(); } return a; }")
        self.emit("static void xn_arr_i_push(xn_arr_i *a, int64_t v) { if (a->len == a->cap) { a->cap *= 2; a->data = (int64_t *)realloc(a->data, sizeof(int64_t) * a->cap); if (a->data == NULL) { abort(); } } a->data[a->len++] = v; }")
        self.emit("static int64_t xn_arr_i_get(const xn_arr_i *a, int64_t i) { if (i < 0 || (size_t)i >= a->len) { abort(); } return a->data[i]; }")
        self.emit("static void xn_arr_i_remove(xn_arr_i *a, int64_t i) { if (i < 0 || (size_t)i >= a->len) { abort(); } for (size_t j = (size_t)i; j + 1 < a->len; j++) { a->data[j] = a->data[j + 1]; } a->len--; }")
        self.emit("static void xn_arr_i_set(xn_arr_i *a, int64_t i, int64_t v) { if (i < 0 || (size_t)i >= a->len) { abort(); } a->data[i] = v; }")
        self.emit("static void xn_arr_i_insert(xn_arr_i *a, int64_t i, int64_t v) { if (i < 0 || (size_t)i > a->len) { abort(); } if (a->len == a->cap) { a->cap *= 2; a->data = (int64_t *)realloc(a->data, sizeof(int64_t) * a->cap); if (a->data == NULL) { abort(); } } for (size_t j = a->len; j > (size_t)i; j--) { a->data[j] = a->data[j - 1]; } a->data[i] = v; a->len++; }")
        self.emit("typedef struct { rt_header hdr; size_t len; size_t cap; double *data; } xn_arr_d;")
        self.emit("static const rt_type RT_TYPE_XN_ARR_D = { \"List\", sizeof(xn_arr_d), NULL, NULL };")
        self.emit("static xn_arr_d *xn_arr_d_new(size_t cap) { xn_arr_d *a = (xn_arr_d *)rt_gc_new(&RT_TYPE_XN_ARR_D); memset((char *)a + sizeof(rt_header), 0, sizeof(xn_arr_d) - sizeof(rt_header)); a->cap = cap ? cap : 4; a->data = (double *)malloc(sizeof(double) * a->cap); if (a->data == NULL) { abort(); } return a; }")
        self.emit("static void xn_arr_d_push(xn_arr_d *a, double v) { if (a->len == a->cap) { a->cap *= 2; a->data = (double *)realloc(a->data, sizeof(double) * a->cap); if (a->data == NULL) { abort(); } } a->data[a->len++] = v; }")
        self.emit("static double xn_arr_d_get(const xn_arr_d *a, int64_t i) { if (i < 0 || (size_t)i >= a->len) { abort(); } return a->data[i]; }")
        self.emit("static void xn_arr_d_remove(xn_arr_d *a, int64_t i) { if (i < 0 || (size_t)i >= a->len) { abort(); } for (size_t j = (size_t)i; j + 1 < a->len; j++) { a->data[j] = a->data[j + 1]; } a->len--; }")
        self.emit("static void xn_arr_d_set(xn_arr_d *a, int64_t i, double v) { if (i < 0 || (size_t)i >= a->len) { abort(); } a->data[i] = v; }")
        self.emit("static void xn_arr_d_insert(xn_arr_d *a, int64_t i, double v) { if (i < 0 || (size_t)i > a->len) { abort(); } if (a->len == a->cap) { a->cap *= 2; a->data = (double *)realloc(a->data, sizeof(double) * a->cap); if (a->data == NULL) { abort(); } } for (size_t j = a->len; j > (size_t)i; j--) { a->data[j] = a->data[j - 1]; } a->data[i] = v; a->len++; }")
        self.emit("typedef struct { rt_header hdr; size_t len; size_t cap; rt_string **data; } xn_arr_s;")
        self.emit("static const rt_type RT_TYPE_XN_ARR_S = { \"List\", sizeof(xn_arr_s), NULL, NULL };")
        self.emit("static xn_arr_s *xn_arr_s_new(size_t cap) { xn_arr_s *a = (xn_arr_s *)rt_gc_new(&RT_TYPE_XN_ARR_S); memset((char *)a + sizeof(rt_header), 0, sizeof(xn_arr_s) - sizeof(rt_header)); a->cap = cap ? cap : 4; a->data = (rt_string **)malloc(sizeof(rt_string *) * a->cap); if (a->data == NULL) { abort(); } return a; }")
        self.emit("static void xn_arr_s_push(xn_arr_s *a, rt_string *v) { if (a->len == a->cap) { a->cap *= 2; a->data = (rt_string **)realloc(a->data, sizeof(rt_string *) * a->cap); if (a->data == NULL) { abort(); } } a->data[a->len++] = v; }")
        self.emit("static rt_string *xn_arr_s_get(const xn_arr_s *a, int64_t i) { if (i < 0 || (size_t)i >= a->len) { abort(); } return a->data[i]; }")
        self.emit("static void xn_arr_s_remove(xn_arr_s *a, int64_t i) { if (i < 0 || (size_t)i >= a->len) { abort(); } for (size_t j = (size_t)i; j + 1 < a->len; j++) { a->data[j] = a->data[j + 1]; } a->len--; }")
        self.emit("static void xn_arr_s_set(xn_arr_s *a, int64_t i, rt_string *v) { if (i < 0 || (size_t)i >= a->len) { abort(); } a->data[i] = v; }")
        self.emit("static void xn_arr_s_insert(xn_arr_s *a, int64_t i, rt_string *v) { if (i < 0 || (size_t)i > a->len) { abort(); } if (a->len == a->cap) { a->cap *= 2; a->data = (rt_string **)realloc(a->data, sizeof(rt_string *) * a->cap); if (a->data == NULL) { abort(); } } for (size_t j = a->len; j > (size_t)i; j--) { a->data[j] = a->data[j - 1]; } a->data[i] = v; a->len++; }")
        self.emit("typedef struct { rt_header hdr; size_t len; size_t cap; void **data; } xn_arr_o;")
        self.emit("static const rt_type RT_TYPE_XN_ARR_O = { \"List\", sizeof(xn_arr_o), NULL, NULL };")
        self.emit("static xn_arr_o *xn_arr_o_new(size_t cap) { xn_arr_o *a = (xn_arr_o *)rt_gc_new(&RT_TYPE_XN_ARR_O); memset((char *)a + sizeof(rt_header), 0, sizeof(xn_arr_o) - sizeof(rt_header)); a->cap = cap ? cap : 4; a->data = (void **)malloc(sizeof(void *) * a->cap); if (a->data == NULL) { abort(); } return a; }")
        self.emit("static void xn_arr_o_push(xn_arr_o *a, void *v) { if (a->len == a->cap) { a->cap *= 2; a->data = (void **)realloc(a->data, sizeof(void *) * a->cap); if (a->data == NULL) { abort(); } } a->data[a->len++] = v; }")
        self.emit("static void *xn_arr_o_get(const xn_arr_o *a, int64_t i) { if (i < 0 || (size_t)i >= a->len) { abort(); } return a->data[i]; }")
        self.emit("static void xn_arr_o_remove(xn_arr_o *a, int64_t i) { if (i < 0 || (size_t)i >= a->len) { abort(); } for (size_t j = (size_t)i; j + 1 < a->len; j++) { a->data[j] = a->data[j + 1]; } a->len--; }")
        self.emit("static void xn_arr_o_set(xn_arr_o *a, int64_t i, void *v) { if (i < 0 || (size_t)i >= a->len) { abort(); } a->data[i] = v; }")
        self.emit("static void xn_arr_o_insert(xn_arr_o *a, int64_t i, void *v) { if (i < 0 || (size_t)i > a->len) { abort(); } if (a->len == a->cap) { a->cap *= 2; a->data = (void **)realloc(a->data, sizeof(void *) * a->cap); if (a->data == NULL) { abort(); } } for (size_t j = a->len; j > (size_t)i; j--) { a->data[j] = a->data[j - 1]; } a->data[i] = v; a->len++; }")
        self.emit("static xn_arr_i *xn_arr_i_copy(const xn_arr_i *a) { xn_arr_i *out = xn_arr_i_new(a->len); if (a->len > 0) { memcpy(out->data, a->data, sizeof(int64_t) * a->len); } out->len = a->len; return out; }")
        self.emit("static xn_arr_d *xn_arr_d_copy(const xn_arr_d *a) { xn_arr_d *out = xn_arr_d_new(a->len); if (a->len > 0) { memcpy(out->data, a->data, sizeof(double) * a->len); } out->len = a->len; return out; }")
        self.emit("static xn_arr_s *xn_arr_s_copy(const xn_arr_s *a) { xn_arr_s *out = xn_arr_s_new(a->len); if (a->len > 0) { memcpy(out->data, a->data, sizeof(rt_string *) * a->len); } out->len = a->len; return out; }")
        self.emit("static xn_arr_o *xn_arr_o_copy(const xn_arr_o *a) { xn_arr_o *out = xn_arr_o_new(a->len); if (a->len > 0) { memcpy(out->data, a->data, sizeof(void *) * a->len); } out->len = a->len; return out; }")
        self.emit("static int xn_str_startswith(rt_string *s, rt_string *p) { if (p->len > s->len) { return 0; } return memcmp(s->bytes, p->bytes, p->len) == 0 ? 1 : 0; }")
        self.emit("static int xn_str_endswith(rt_string *s, rt_string *p) { if (p->len > s->len) { return 0; } return memcmp(s->bytes + (s->len - p->len), p->bytes, p->len) == 0 ? 1 : 0; }")
        self.emit("static rt_string *xn_str_trim(rt_string *s) { size_t a = 0, b = s->len; while (a < b && (s->bytes[a] == ' ' || s->bytes[a] == '\\t' || s->bytes[a] == '\\n' || s->bytes[a] == '\\r' || s->bytes[a] == '\\v' || s->bytes[a] == '\\f')) { a++; } while (b > a && (s->bytes[b-1] == ' ' || s->bytes[b-1] == '\\t' || s->bytes[b-1] == '\\n' || s->bytes[b-1] == '\\r' || s->bytes[b-1] == '\\v' || s->bytes[b-1] == '\\f')) { b--; } rt_string *r = rt_string_alloc(b - a); if (b > a) { memcpy(r->bytes, s->bytes + a, b - a); } r->bytes[b-a] = 0; return r; }")
        self.emit("static rt_string *xn_str_case(rt_string *s, int upper) { rt_string *r = rt_string_alloc(s->len); for (size_t i = 0; i < s->len; i++) { unsigned char c = (unsigned char)s->bytes[i]; if (upper && c >= 'a' && c <= 'z') { c = (unsigned char)(c - 32); } else if (!upper && c >= 'A' && c <= 'Z') { c = (unsigned char)(c + 32); } r->bytes[i] = (char)c; } r->bytes[s->len] = 0; return r; }")
        self.emit("static rt_string *xn_str_replace(rt_string *s, rt_string *from, rt_string *to) { if (from->len == 0) { return s; } size_t cap = s->len + 8, n = 0; char *buf = (char *)malloc(cap); if (buf == NULL) { abort(); } for (size_t i = 0; i < s->len; ) { if (i + from->len <= s->len && memcmp(s->bytes + i, from->bytes, from->len) == 0) { while (n + to->len + 1 > cap) { cap *= 2; buf = (char *)realloc(buf, cap); if (buf == NULL) { abort(); } } memcpy(buf + n, to->bytes, to->len); n += to->len; i += from->len; } else { while (n + 2 > cap) { cap *= 2; buf = (char *)realloc(buf, cap); if (buf == NULL) { abort(); } } buf[n++] = s->bytes[i++]; } } buf[n] = 0; rt_string *r = rt_string_from_c(buf); free(buf); return r; }")
        self.emit("static xn_arr_s *xn_str_split(rt_string *s, rt_string *sep) { xn_arr_s *out = xn_arr_s_new(4); if (sep->len == 0) { xn_arr_s_push(out, s); return out; } size_t start = 0; size_t i = 0; while (i + sep->len <= s->len) { if (memcmp(s->bytes + i, sep->bytes, sep->len) == 0) { size_t n = i - start; rt_string *p = rt_string_alloc(n); if (n > 0) { memcpy(p->bytes, s->bytes + start, n); } p->bytes[n] = 0; xn_arr_s_push(out, p); i = i + sep->len; start = i; } else { i++; } } { size_t n = s->len - start; rt_string *p = rt_string_alloc(n); if (n > 0) { memcpy(p->bytes, s->bytes + start, n); } p->bytes[n] = 0; xn_arr_s_push(out, p); } return out; }")
        self.emit("static rt_string *xn_arr_s_join(xn_arr_s *a, rt_string *sep) { size_t n = 0; for (size_t i = 0; i < a->len; i++) { n += a->data[i]->len; if (i > 0) { n += sep->len; } } rt_string *r = rt_string_alloc(n); size_t off = 0; for (size_t i = 0; i < a->len; i++) { if (i > 0) { memcpy(r->bytes + off, sep->bytes, sep->len); off += sep->len; } memcpy(r->bytes + off, a->data[i]->bytes, a->data[i]->len); off += a->data[i]->len; } r->bytes[n] = 0; return r; }")
        self.emit("")
        self.emit("typedef struct { rt_header hdr; size_t len; size_t cap; rt_string **keys; int64_t *vals; } xn_map_s_i;")
        self.emit("static const rt_type RT_TYPE_XN_MAP_S_I = { \"Map\", sizeof(xn_map_s_i), NULL, NULL };")
        self.emit("static xn_map_s_i *xn_map_s_i_new(size_t cap) { xn_map_s_i *m = (xn_map_s_i *)rt_gc_new(&RT_TYPE_XN_MAP_S_I); memset((char *)m + sizeof(rt_header), 0, sizeof(xn_map_s_i) - sizeof(rt_header)); m->cap = cap ? cap : 4; m->keys = (rt_string **)malloc(sizeof(rt_string *) * m->cap); m->vals = (int64_t *)malloc(sizeof(int64_t) * m->cap); if (m->keys == NULL || m->vals == NULL) { abort(); } return m; }")
        self.emit("static long xn_map_s_i_find(const xn_map_s_i *m, rt_string *key) { for (size_t i = 0; i < m->len; i++) { if (m->keys[i]->len == key->len && memcmp(m->keys[i]->bytes, key->bytes, key->len) == 0) { return (long)i; } } return -1; }")
        self.emit("static int xn_map_s_i_has(const xn_map_s_i *m, rt_string *key) { return xn_map_s_i_find(m, key) >= 0 ? 1 : 0; }")
        self.emit("static void xn_map_s_i_put(xn_map_s_i *m, rt_string *key, int64_t val) { long i = xn_map_s_i_find(m, key); if (i >= 0) { m->vals[i] = val; return; } if (m->len == m->cap) { m->cap *= 2; m->keys = (rt_string **)realloc(m->keys, sizeof(rt_string *) * m->cap); m->vals = (int64_t *)realloc(m->vals, sizeof(int64_t) * m->cap); if (m->keys == NULL || m->vals == NULL) { abort(); } } m->keys[m->len] = key; m->vals[m->len] = val; m->len++; }")
        self.emit("static int64_t xn_map_s_i_getOr(const xn_map_s_i *m, rt_string *key, int64_t dflt) { long i = xn_map_s_i_find(m, key); return i >= 0 ? m->vals[i] : dflt; }")
        self.emit("static int xn_map_s_i_put_replaced(xn_map_s_i *m, rt_string *key, int64_t val) { long i = xn_map_s_i_find(m, key); if (i >= 0) { m->vals[i] = val; return 1; } if (m->len == m->cap) { m->cap *= 2; m->keys = (rt_string **)realloc(m->keys, sizeof(rt_string *) * m->cap); m->vals = (int64_t *)realloc(m->vals, sizeof(int64_t) * m->cap); if (m->keys == NULL || m->vals == NULL) { abort(); } } m->keys[m->len] = key; m->vals[m->len] = val; m->len++; return 0; }")
        self.emit("static int xn_map_s_i_remove(xn_map_s_i *m, rt_string *key) { long i = xn_map_s_i_find(m, key); if (i < 0) { return 0; } for (size_t j = (size_t)i; j + 1 < m->len; j++) { m->keys[j] = m->keys[j + 1]; m->vals[j] = m->vals[j + 1]; } m->len--; return 1; }")
        self.emit("static int64_t xn_map_s_i_remove_value(xn_map_s_i *m, rt_string *key, int64_t fallback) { long i = xn_map_s_i_find(m, key); if (i < 0) { return fallback; } int64_t v = m->vals[i]; for (size_t j = (size_t)i; j + 1 < m->len; j++) { m->keys[j] = m->keys[j + 1]; m->vals[j] = m->vals[j + 1]; } m->len--; return v; }")
        self.emit("static xn_arr_o *xn_map_s_i_entries(const xn_map_s_i *m);")
        self.emit("static xn_arr_s *xn_map_s_i_keys(const xn_map_s_i *m) { xn_arr_s *out = xn_arr_s_new(m->len); for (size_t i = 0; i < m->len; i++) { xn_arr_s_push(out, m->keys[i]); } return out; }")
        self.emit("static xn_arr_i *xn_map_s_i_values(const xn_map_s_i *m) { xn_arr_i *out = xn_arr_i_new(m->len); for (size_t i = 0; i < m->len; i++) { xn_arr_i_push(out, m->vals[i]); } return out; }")
        self.emit("")
        self.emit("typedef struct { rt_header hdr; size_t len; size_t cap; int64_t *data; } xn_set_i;")
        self.emit("static const rt_type RT_TYPE_XN_SET_I = { \"Set\", sizeof(xn_set_i), NULL, NULL };")
        self.emit("static xn_set_i *xn_set_i_new(void) { xn_set_i *s = (xn_set_i *)rt_gc_new(&RT_TYPE_XN_SET_I); memset((char *)s + sizeof(rt_header), 0, sizeof(xn_set_i) - sizeof(rt_header)); s->cap = 4; s->data = (int64_t *)malloc(sizeof(int64_t) * s->cap); if (s->data == NULL) { abort(); } return s; }")
        self.emit("static int xn_set_i_has(const xn_set_i *s, int64_t v) { for (size_t i = 0; i < s->len; i++) { if (s->data[i] == v) { return 1; } } return 0; }")
        self.emit("static int xn_set_i_add(xn_set_i *s, int64_t v) { if (xn_set_i_has(s, v)) { return 0; } if (s->len == s->cap) { s->cap *= 2; s->data = (int64_t *)realloc(s->data, sizeof(int64_t) * s->cap); if (s->data == NULL) { abort(); } } s->data[s->len++] = v; return 1; }")
        self.emit("static int xn_set_i_remove(xn_set_i *s, int64_t v) { for (size_t i = 0; i < s->len; i++) { if (s->data[i] == v) { for (size_t j = i; j + 1 < s->len; j++) { s->data[j] = s->data[j + 1]; } s->len--; return 1; } } return 0; }")
        self.emit("typedef struct { rt_header hdr; size_t len; size_t cap; int64_t *keys; int64_t *vals; } xn_map_i_i;")
        self.emit("static const rt_type RT_TYPE_XN_MAP_I_I = { \"Map\", sizeof(xn_map_i_i), NULL, NULL };")
        self.emit("static xn_map_i_i *xn_map_i_i_new(size_t cap) { xn_map_i_i *m = (xn_map_i_i *)rt_gc_new(&RT_TYPE_XN_MAP_I_I); memset((char *)m + sizeof(rt_header), 0, sizeof(xn_map_i_i) - sizeof(rt_header)); m->cap = cap ? cap : 4; m->keys = (int64_t *)malloc(sizeof(int64_t) * m->cap); m->vals = (int64_t *)malloc(sizeof(int64_t) * m->cap); if (m->keys == NULL || m->vals == NULL) { abort(); } return m; }")
        self.emit("static long xn_map_i_i_find(const xn_map_i_i *m, int64_t key) { for (size_t i = 0; i < m->len; i++) { if (m->keys[i] == key) { return (long)i; } } return -1; }")
        self.emit("static int xn_map_i_i_has(const xn_map_i_i *m, int64_t key) { return xn_map_i_i_find(m, key) >= 0 ? 1 : 0; }")
        self.emit("static int64_t xn_map_i_i_getOr(const xn_map_i_i *m, int64_t key, int64_t fallback) { long i = xn_map_i_i_find(m, key); return i >= 0 ? m->vals[i] : fallback; }")
        self.emit("static int xn_map_i_i_put_replaced(xn_map_i_i *m, int64_t key, int64_t val) { long i = xn_map_i_i_find(m, key); if (i >= 0) { m->vals[i] = val; return 1; } if (m->len == m->cap) { m->cap *= 2; m->keys = (int64_t *)realloc(m->keys, sizeof(int64_t) * m->cap); m->vals = (int64_t *)realloc(m->vals, sizeof(int64_t) * m->cap); if (m->keys == NULL || m->vals == NULL) { abort(); } } m->keys[m->len] = key; m->vals[m->len] = val; m->len++; return 0; }")
        self.emit("static int xn_map_i_i_remove(xn_map_i_i *m, int64_t key) { long i = xn_map_i_i_find(m, key); if (i < 0) { return 0; } for (size_t j = (size_t)i; j + 1 < m->len; j++) { m->keys[j] = m->keys[j + 1]; m->vals[j] = m->vals[j + 1]; } m->len--; return 1; }")
        self.emit("static int64_t xn_map_i_i_remove_value(xn_map_i_i *m, int64_t key, int64_t fallback) { long i = xn_map_i_i_find(m, key); if (i < 0) { return fallback; } int64_t v = m->vals[i]; for (size_t j = (size_t)i; j + 1 < m->len; j++) { m->keys[j] = m->keys[j + 1]; m->vals[j] = m->vals[j + 1]; } m->len--; return v; }")
        self.emit("static xn_arr_i *xn_map_i_i_keys(const xn_map_i_i *m) { xn_arr_i *out = xn_arr_i_new(m->len); for (size_t i = 0; i < m->len; i++) { xn_arr_i_push(out, m->keys[i]); } return out; }")
        self.emit("static xn_arr_i *xn_map_i_i_values(const xn_map_i_i *m) { xn_arr_i *out = xn_arr_i_new(m->len); for (size_t i = 0; i < m->len; i++) { xn_arr_i_push(out, m->vals[i]); } return out; }")
        self.emit("static xn_arr_o *xn_map_i_i_entries(const xn_map_i_i *m);")
        self.emit("typedef struct { rt_header hdr; size_t len; size_t cap; rt_string **data; } xn_set_s;")
        self.emit("static const rt_type RT_TYPE_XN_SET_S = { \"Set\", sizeof(xn_set_s), NULL, NULL };")
        self.emit("static xn_set_s *xn_set_s_new(void) { xn_set_s *s = (xn_set_s *)rt_gc_new(&RT_TYPE_XN_SET_S); memset((char *)s + sizeof(rt_header), 0, sizeof(xn_set_s) - sizeof(rt_header)); s->cap = 4; s->data = (rt_string **)malloc(sizeof(rt_string *) * s->cap); if (s->data == NULL) { abort(); } return s; }")
        self.emit("static int xn_set_s_has(const xn_set_s *s, rt_string *v) { for (size_t i = 0; i < s->len; i++) { if (s->data[i]->len == v->len && memcmp(s->data[i]->bytes, v->bytes, v->len) == 0) { return 1; } } return 0; }")
        self.emit("static int xn_set_s_add(xn_set_s *s, rt_string *v) { if (xn_set_s_has(s, v)) { return 0; } if (s->len == s->cap) { s->cap *= 2; s->data = (rt_string **)realloc(s->data, sizeof(rt_string *) * s->cap); if (s->data == NULL) { abort(); } } s->data[s->len++] = v; return 1; }")
        self.emit("static int xn_set_s_remove(xn_set_s *s, rt_string *v) { for (size_t i = 0; i < s->len; i++) { if (s->data[i]->len == v->len && memcmp(s->data[i]->bytes, v->bytes, v->len) == 0) { for (size_t j = i; j + 1 < s->len; j++) { s->data[j] = s->data[j + 1]; } s->len--; return 1; } } return 0; }")
        self.emit("typedef struct { rt_header hdr; size_t len; size_t cap; void **keys; void **vals; int keyKind; int valKind; } xn_map_g;")
        self.emit("static const rt_type RT_TYPE_XN_MAP_G = { \"Map\", sizeof(xn_map_g), NULL, NULL };")
        self.emit("static void *xn_double_to_ptr(double v) { uint64_t bits; memcpy(&bits, &v, sizeof(bits)); return (void *)(uintptr_t)bits; }")
        self.emit("static double xn_ptr_to_double(void *p) { uint64_t bits = (uint64_t)(uintptr_t)p; double v; memcpy(&v, &bits, sizeof(v)); return v; }")
        self.emit("static int xn_map_g_key_eq(int kind, void *a, void *b) { if (kind == 1) { return xn_str_eq((rt_string *)a, (rt_string *)b); } if (kind == 2) { return (uint64_t)(uintptr_t)a == (uint64_t)(uintptr_t)b; } return a == b; }")
        self.emit("static xn_map_g *xn_map_g_new(size_t cap, int kk, int vk) { xn_map_g *m = (xn_map_g *)rt_gc_new(&RT_TYPE_XN_MAP_G); memset((char *)m + sizeof(rt_header), 0, sizeof(xn_map_g) - sizeof(rt_header)); m->cap = cap ? cap : 4; m->keys = (void **)malloc(sizeof(void *) * m->cap); m->vals = (void **)malloc(sizeof(void *) * m->cap); if (m->keys == NULL || m->vals == NULL) { abort(); } m->keyKind = kk; m->valKind = vk; return m; }")
        self.emit("static long xn_map_g_find(const xn_map_g *m, void *key) { for (size_t i = 0; i < m->len; i++) { if (xn_map_g_key_eq(m->keyKind, m->keys[i], key)) { return (long)i; } } return -1; }")
        self.emit("static int xn_map_g_has(const xn_map_g *m, void *key) { return xn_map_g_find(m, key) >= 0 ? 1 : 0; }")
        self.emit("static int xn_map_g_put_replaced(xn_map_g *m, void *key, void *val) { long i = xn_map_g_find(m, key); if (i >= 0) { m->vals[i] = val; return 1; } if (m->len == m->cap) { m->cap *= 2; m->keys = (void **)realloc(m->keys, sizeof(void *) * m->cap); m->vals = (void **)realloc(m->vals, sizeof(void *) * m->cap); if (m->keys == NULL || m->vals == NULL) { abort(); } } m->keys[m->len] = key; m->vals[m->len] = val; m->len++; return 0; }")
        self.emit("static void *xn_map_g_getOr(const xn_map_g *m, void *key, void *fallback) { long i = xn_map_g_find(m, key); return i >= 0 ? m->vals[i] : fallback; }")
        self.emit("static int xn_map_g_remove(xn_map_g *m, void *key) { long i = xn_map_g_find(m, key); if (i < 0) { return 0; } for (size_t j = (size_t)i; j + 1 < m->len; j++) { m->keys[j] = m->keys[j + 1]; m->vals[j] = m->vals[j + 1]; } m->len--; return 1; }")
        self.emit("static void *xn_map_g_remove_value(xn_map_g *m, void *key, void *fallback) { long i = xn_map_g_find(m, key); if (i < 0) { return fallback; } void *v = m->vals[i]; for (size_t j = (size_t)i; j + 1 < m->len; j++) { m->keys[j] = m->keys[j + 1]; m->vals[j] = m->vals[j + 1]; } m->len--; return v; }")
        self.emit("typedef struct { rt_header hdr; size_t len; size_t cap; void **data; int elemKind; } xn_set_g;")
        self.emit("static const rt_type RT_TYPE_XN_SET_G = { \"Set\", sizeof(xn_set_g), NULL, NULL };")
        self.emit("static xn_set_g *xn_set_g_new(int ek) { xn_set_g *s = (xn_set_g *)rt_gc_new(&RT_TYPE_XN_SET_G); memset((char *)s + sizeof(rt_header), 0, sizeof(xn_set_g) - sizeof(rt_header)); s->cap = 4; s->data = (void **)malloc(sizeof(void *) * s->cap); if (s->data == NULL) { abort(); } s->elemKind = ek; return s; }")
        self.emit("static int xn_set_g_has(const xn_set_g *s, void *v) { for (size_t i = 0; i < s->len; i++) { if (xn_map_g_key_eq(s->elemKind, s->data[i], v)) { return 1; } } return 0; }")
        self.emit("static int xn_set_g_add(xn_set_g *s, void *v) { if (xn_set_g_has(s, v)) { return 0; } if (s->len == s->cap) { s->cap *= 2; s->data = (void **)realloc(s->data, sizeof(void *) * s->cap); if (s->data == NULL) { abort(); } } s->data[s->len++] = v; return 1; }")
        self.emit("static int xn_set_g_remove(xn_set_g *s, void *v) { for (size_t i = 0; i < s->len; i++) { if (xn_map_g_key_eq(s->elemKind, s->data[i], v)) { for (size_t j = i; j + 1 < s->len; j++) { s->data[j] = s->data[j + 1]; } s->len--; return 1; } } return 0; }")
        Int gmi = 0
        while gmi < self.genericMaps.length() {
            String gty = self.genericMaps.get(gmi)
            String kty = self.mapKey(gty)
            String vty = self.mapValue(gty)
            String kac = self.arrayCName("List<" + kty + ">")
            String vac = self.arrayCName("List<" + vty + ">")
            String entryCls = self.entryClassName(kty, vty)
            self.emit("static " + kac + " *" + self.genericMapKeysName(gty) + "(const xn_map_g *m);")
            self.emit("static " + vac + " *" + self.genericMapValuesName(gty) + "(const xn_map_g *m);")
            if self.isClass(entryCls) {
                self.emit("static xn_arr_o *" + self.genericMapEntriesName(gty) + "(const xn_map_g *m);")
            }
            gmi = gmi + 1
        }
        self.emit("")
        self.emit("const char *mini_read_file(const char *path, size_t len);")
        self.emit("const char *mini_list_x(const char *path, size_t len);")
        self.emit("static const char *mini_platform(void) { return \"darwin\"; }")
        self.emit("static int32_t mini_file_exists(const char *path_bytes, size_t path_len) { char *p = (char *)malloc(path_len + 1); if (p == NULL) { return 0; } memcpy(p, path_bytes, path_len); p[path_len] = 0; int ok = access(p, F_OK) == 0; free(p); return ok ? 1 : 0; }")
        self.emit("int32_t xdkc_p_resource_exists(const char *path, size_t len);")
        self.emit("const char *xdkc_p_read_resource_text(const char *path, size_t len);")
        self.emit("int64_t xdkc_p_resource_count(void);")
        self.emit("const char *xdkc_read_file_text(const char *bytes, size_t len);")
        self.emit("int32_t xdkc_read_file_text_error(void);")
        self.emit("int32_t xdkc_diagnose_rc(const char *bytes, size_t len);")
        self.emit("int32_t xdkc_exit_rc(int32_t code);")
        self.emit("int64_t xdkc_now_mono_ms(void);")
        self.emit("int64_t xdkc_now_wall_ms(void);")
        self.emit("typedef struct { int ok; int64_t value; rt_string *error; } xn_Result_Int_String;")
        self.emit("typedef struct { int ok; int64_t i; double d; rt_string *s; void *p; void *err; __int128 q; } xn_Result;")
        self.emit("static void *xn_box_result(xn_Result v) { xn_Result *p = (xn_Result *)malloc(sizeof(xn_Result)); if (p == NULL) { abort(); } *p = v; return (void *)p; }")
        self.emit("typedef struct { rt_header hdr; int64_t kind; rt_string *message; } xn_builtin_error;")
        self.emit("static const rt_type RT_TYPE_XN_BUILTIN_ERROR = { \"BuiltinError\", sizeof(xn_builtin_error), NULL, NULL };")
        self.emit("static xn_builtin_error *xn_builtin_error_new(int64_t kind, const char *message) { xn_builtin_error *e = (xn_builtin_error *)rt_gc_new(&RT_TYPE_XN_BUILTIN_ERROR); memset((char *)e + sizeof(rt_header), 0, sizeof(xn_builtin_error) - sizeof(rt_header)); e->kind = kind; e->message = rt_string_from_c(message); return e; }")
        self.emit("static xn_Result xn_arr_i_try_remove(xn_arr_i *a, int64_t i) { if (i < 0 || (size_t)i >= a->len) { return (xn_Result){ .ok = 0, .err = (void *)xn_builtin_error_new(0, \"tryRemove: index out of range\") }; } int64_t v = a->data[i]; for (size_t j = (size_t)i; j + 1 < a->len; j++) { a->data[j] = a->data[j + 1]; } a->len--; return (xn_Result){ .ok = 1, .i = v }; }")
        self.emit("static xn_Result xn_arr_d_try_remove(xn_arr_d *a, int64_t i) { if (i < 0 || (size_t)i >= a->len) { return (xn_Result){ .ok = 0, .err = (void *)xn_builtin_error_new(0, \"tryRemove: index out of range\") }; } double v = a->data[i]; for (size_t j = (size_t)i; j + 1 < a->len; j++) { a->data[j] = a->data[j + 1]; } a->len--; return (xn_Result){ .ok = 1, .d = v }; }")
        self.emit("static xn_Result xn_arr_s_try_remove(xn_arr_s *a, int64_t i) { if (i < 0 || (size_t)i >= a->len) { return (xn_Result){ .ok = 0, .err = (void *)xn_builtin_error_new(0, \"tryRemove: index out of range\") }; } rt_string *v = a->data[i]; for (size_t j = (size_t)i; j + 1 < a->len; j++) { a->data[j] = a->data[j + 1]; } a->len--; return (xn_Result){ .ok = 1, .s = v }; }")
        self.emit("static xn_Result xn_arr_o_try_remove(xn_arr_o *a, int64_t i) { if (i < 0 || (size_t)i >= a->len) { return (xn_Result){ .ok = 0, .err = (void *)xn_builtin_error_new(0, \"tryRemove: index out of range\") }; } void *v = a->data[i]; for (size_t j = (size_t)i; j + 1 < a->len; j++) { a->data[j] = a->data[j + 1]; } a->len--; return (xn_Result){ .ok = 1, .p = v }; }")
        self.emit("typedef struct { rt_header hdr; size_t len; size_t cap; xn_Result *data; } xn_arr_r;")
        self.emit("static const rt_type RT_TYPE_XN_ARR_R = { \"List\", sizeof(xn_arr_r), NULL, NULL };")
        self.emit("static xn_arr_r *xn_arr_r_new(size_t cap) { xn_arr_r *a = (xn_arr_r *)rt_gc_new(&RT_TYPE_XN_ARR_R); memset((char *)a + sizeof(rt_header), 0, sizeof(xn_arr_r) - sizeof(rt_header)); a->cap = cap ? cap : 4; a->data = (xn_Result *)malloc(sizeof(xn_Result) * a->cap); if (a->data == NULL) { abort(); } return a; }")
        self.emit("static void xn_arr_r_push(xn_arr_r *a, xn_Result v) { if (a->len == a->cap) { a->cap *= 2; a->data = (xn_Result *)realloc(a->data, sizeof(xn_Result) * a->cap); if (a->data == NULL) { abort(); } } a->data[a->len++] = v; }")
        self.emit("static xn_Result xn_arr_r_get(const xn_arr_r *a, int64_t i) { if (i < 0 || (size_t)i >= a->len) { abort(); } return a->data[i]; }")
        self.emit("static void xn_arr_r_set(xn_arr_r *a, int64_t i, xn_Result v) { if (i < 0 || (size_t)i >= a->len) { abort(); } a->data[i] = v; }")
        self.emit("static void xn_arr_r_remove(xn_arr_r *a, int64_t i) { if (i < 0 || (size_t)i >= a->len) { abort(); } for (size_t j = (size_t)i; j + 1 < a->len; j++) { a->data[j] = a->data[j + 1]; } a->len--; }")
        self.emit("static void xn_arr_r_insert(xn_arr_r *a, int64_t i, xn_Result v) { if (i < 0 || (size_t)i > a->len) { abort(); } if (a->len == a->cap) { a->cap *= 2; a->data = (xn_Result *)realloc(a->data, sizeof(xn_Result) * a->cap); if (a->data == NULL) { abort(); } } for (size_t j = a->len; j > (size_t)i; j--) { a->data[j] = a->data[j - 1]; } a->data[i] = v; a->len++; }")
        self.emit("static xn_arr_r *xn_arr_r_copy(const xn_arr_r *a) { xn_arr_r *out = xn_arr_r_new(a->len); if (a->len > 0) { memcpy(out->data, a->data, sizeof(xn_Result) * a->len); } out->len = a->len; return out; }")
        self.emit("static xn_Result xn_channel_send_int(xrt_channel *c, int64_t v, xrt_context *ctx) { xn_Result r; int32_t rc = xrt_channel_send(c, (void *)(intptr_t)v, ctx); r.ok = rc == 0; r.i = 0; r.d = 0; r.s = NULL; r.p = NULL; r.err = (rc == 0) ? NULL : (void *)(intptr_t)rc; return r; }")
        self.emit("static xn_Result xn_channel_recv_int(xrt_channel *c, xrt_context *ctx) { void *v = NULL; xn_Result r; int32_t rc = xrt_channel_receive(c, &v, ctx); r.ok = rc == 0; r.i = rc == 0 ? (int64_t)(intptr_t)v : 0; r.d = 0; r.s = NULL; r.p = NULL; r.err = (rc == 0) ? NULL : (void *)(intptr_t)rc; return r; }")
        self.emit("static xn_Result xn_channel_send_ptr(xrt_channel *c, void *v, xrt_context *ctx) { xn_Result r; int32_t rc = xrt_channel_send(c, v, ctx); r.ok = rc == 0; r.i = 0; r.d = 0; r.s = NULL; r.p = NULL; r.err = (rc == 0) ? NULL : (void *)(intptr_t)rc; return r; }")
        self.emit("static xn_Result xn_channel_recv_ptr(xrt_channel *c, xrt_context *ctx) { void *v = NULL; xn_Result r; int32_t rc = xrt_channel_receive(c, &v, ctx); r.ok = rc == 0; r.i = (int64_t)(intptr_t)v; r.d = 0; r.s = (rt_string *)v; r.p = v; r.err = (rc == 0) ? NULL : (void *)(intptr_t)rc; return r; }")
        self.emit("static xn_Result xn_channel_send_double(xrt_channel *c, double v, xrt_context *ctx) { uint64_t bits; memcpy(&bits, &v, sizeof(bits)); xn_Result r; memset(&r, 0, sizeof(r)); int32_t rc = xrt_channel_send(c, (void *)(uintptr_t)bits, ctx); r.ok = rc == 0; r.err = (rc == 0) ? NULL : (void *)(intptr_t)rc; return r; }")
        self.emit("static xn_Result xn_channel_recv_double(xrt_channel *c, xrt_context *ctx) { void *v = NULL; xn_Result r; memset(&r, 0, sizeof(r)); int32_t rc = xrt_channel_receive(c, &v, ctx); r.ok = rc == 0; if (rc == 0) { uint64_t bits = (uint64_t)(uintptr_t)v; memcpy(&r.d, &bits, sizeof(double)); } r.err = (rc == 0) ? NULL : (void *)(intptr_t)rc; return r; }")
        self.emit("static const xrt_channel_ops xn_channel_box_ops = { NULL, free };")
        self.emit("static xn_Result xn_channel_send_int128(xrt_channel *c, __int128 v, xrt_context *ctx) { __int128 *p = (__int128 *)malloc(sizeof(__int128)); if (p == NULL) { abort(); } *p = v; xn_Result r; memset(&r, 0, sizeof(r)); int32_t rc = xrt_channel_send(c, (void *)p, ctx); if (rc != 0) { free(p); } r.ok = rc == 0; r.err = (rc == 0) ? NULL : (void *)(intptr_t)rc; return r; }")
        self.emit("static xn_Result xn_channel_recv_int128(xrt_channel *c, xrt_context *ctx) { void *v = NULL; xn_Result r; memset(&r, 0, sizeof(r)); int32_t rc = xrt_channel_receive(c, &v, ctx); r.ok = rc == 0; if (rc == 0) { __int128 *p = (__int128 *)v; r.q = *p; free(p); } r.err = (rc == 0) ? NULL : (void *)(intptr_t)rc; return r; }")
        self.emit("static xn_Result xn_channel_send_result(xrt_channel *c, xn_Result v, xrt_context *ctx) { xn_Result *p = (xn_Result *)malloc(sizeof(xn_Result)); if (p == NULL) { abort(); } *p = v; xn_Result r; memset(&r, 0, sizeof(r)); int32_t rc = xrt_channel_send(c, (void *)p, ctx); if (rc != 0) { free(p); } r.ok = rc == 0; r.err = (rc == 0) ? NULL : (void *)(intptr_t)rc; return r; }")
        self.emit("static xn_Result xn_channel_recv_result(xrt_channel *c, xrt_context *ctx) { void *v = NULL; xn_Result r; memset(&r, 0, sizeof(r)); int32_t rc = xrt_channel_receive(c, &v, ctx); r.ok = rc == 0; if (rc == 0) { xn_Result *p = (xn_Result *)v; r.p = (void *)malloc(sizeof(xn_Result)); if (r.p == NULL) { abort(); } *(xn_Result *)r.p = *p; free(p); } r.err = (rc == 0) ? NULL : (void *)(intptr_t)rc; return r; }")
        self.emit("static xn_Result xn_channel_send_result_is(xrt_channel *c, xn_Result_Int_String v, xrt_context *ctx) { xn_Result *p = (xn_Result *)malloc(sizeof(xn_Result)); if (p == NULL) { abort(); } memset(p, 0, sizeof(xn_Result)); p->ok = v.ok; p->i = v.value; p->s = v.error; p->err = v.error; xn_Result r; memset(&r, 0, sizeof(r)); int32_t rc = xrt_channel_send(c, (void *)p, ctx); if (rc != 0) { free(p); } r.ok = rc == 0; r.err = (rc == 0) ? NULL : (void *)(intptr_t)rc; return r; }")
        self.emit("static xn_Result xn_channel_recv_result_is(xrt_channel *c, xrt_context *ctx) { void *v = NULL; xn_Result r; memset(&r, 0, sizeof(r)); int32_t rc = xrt_channel_receive(c, &v, ctx); r.ok = rc == 0; if (rc == 0) { xn_Result *p = (xn_Result *)v; xn_Result_Int_String *out = (xn_Result_Int_String *)malloc(sizeof(xn_Result_Int_String)); if (out == NULL) { abort(); } out->ok = p->ok; out->value = p->i; out->error = (rt_string *)p->err; r.p = (void *)out; free(p); } r.err = (rc == 0) ? NULL : (void *)(intptr_t)rc; return r; }")
        self.emit("static xn_Result xn_mutex_lock(xrt_mutex *m, xn_closure cl, xrt_with_lock_body body) { xn_Result r; memset(&r, 0, sizeof(r)); int32_t rc = xrt_mutex_with_lock(m, body, &cl, NULL); r.ok = rc == 0; if (rc != 0) { r.err = (void *)(intptr_t)rc; } return r; }")
        self.emit("static xrt_task *xn_task_spawn(xrt_task_group *g, xn_closure cl, xrt_task_body body) { xn_closure *env = (xn_closure *)malloc(sizeof(xn_closure)); if (env == NULL) { abort(); } *env = cl; xrt_task *t = NULL; xrt_task_group_spawn(g, body, env, &t); return t; }")
        self.emit("static xn_Result xn_task_result_map(xrt_task_result *tr) { xn_Result r; memset(&r, 0, sizeof(r)); if (!tr->ok) { r.ok = 0; r.err = (void *)(intptr_t)tr->kind; return r; } r.ok = 1; r.i = (int64_t)(intptr_t)tr->value; r.s = (rt_string *)tr->value; r.p = tr->value; return r; }")
        self.emit("static xn_Result xn_task_join(xrt_task *t) { xrt_task_result tr; memset(&tr, 0, sizeof(tr)); int32_t rc = xrt_task_join(t, &tr); if (rc != 0) { xn_Result r; memset(&r, 0, sizeof(r)); r.err = (void *)(intptr_t)rc; return r; } return xn_task_result_map(&tr); }")
        self.emit("static xn_Result xn_task_join_deadline(xrt_task *t, int64_t dl) { xrt_task_result tr; memset(&tr, 0, sizeof(tr)); int32_t rc = xrt_task_join_deadline(t, dl, &tr); if (rc != 0) { xn_Result r; memset(&r, 0, sizeof(r)); r.err = (void *)(intptr_t)rc; return r; } return xn_task_result_map(&tr); }")
        self.emit("static xn_Result xn_task_group_close(xrt_task_group *g) { xrt_task_result tr; memset(&tr, 0, sizeof(tr)); int32_t rc = xrt_task_group_close(g, &tr); xn_Result r; memset(&r, 0, sizeof(r)); if (rc != 0) { r.err = (void *)(intptr_t)rc; return r; } if (!tr.ok) { r.err = (void *)(intptr_t)tr.kind; return r; } r.ok = 1; return r; }")
        self.emit("")
        self.emitFfiDecls()
        Int i = 0
        while i < self.program.kids.length() {
            AstNode n = self.program.kids.get(i)
            if n.kind == "Class" || n.kind == "Struct" || (n.kind == "Enum" && self.isDataEnum(n.text)) {
                self.emit("typedef struct xn_Cls_" + n.text + " xn_Cls_" + n.text + ";")
            }
            i = i + 1
        }
        // Forward-declare every class constructor and method before any class
        // body. Monomorphization can place a callee after its caller.
        i = 0
        while i < self.program.kids.length() {
            AstNode n = self.program.kids.get(i)
            if ((n.kind == "Class" || n.kind == "Struct" ||
                 (n.kind == "Enum" && self.isDataEnum(n.text))) && !hasTypeParams(n)) {
                List<AstNode> ctors = self.ctorsOf(n)
                if ctors.length() == 0 {
                    self.emit("static xn_Cls_" + n.text + " *xn_Cls_" + n.text + "_new(void);")
                } else {
                    Int ctorIndex = 0
                    while ctorIndex < ctors.length() {
                        AstNode ctor = ctors.get(ctorIndex)
                        List<AstNode> cps = self.paramsOf(ctor)
                        String suffix = ""
                        if ctorIndex > 0 {
                            suffix = "_" + str(cps.length())
                        }
                        String csig = "static xn_Cls_" + n.text + " *xn_Cls_" + n.text + "_new" + suffix + "("
                        if cps.length() == 0 {
                            csig = csig + "void"
                        } else {
                            Int ci = 0
                            while ci < cps.length() {
                                if ci > 0 {
                                    csig = csig + ", "
                                }
                                List<String> cpp = cps.get(ci).text.split(" ")
                                if cpp.length() >= 2 {
                                    csig = csig + self.ctype(cpp.get(0)) + " " + cpp.get(1)
                                }
                                ci = ci + 1
                            }
                        }
                        self.emit(csig + ");")
                        ctorIndex = ctorIndex + 1
                    }
                }
                Int mi = 0
                while mi < n.kids.length() {
                    if n.kids.get(mi).kind == "Method" {
                        self.emit(self.methodSig(n.kids.get(mi), n.text) + ";")
                    }
                    mi = mi + 1
                }
            }
            i = i + 1
        }
        i = 0
        while i < self.program.kids.length() {
            AstNode n = self.program.kids.get(i)
            if n.kind == "TopField" {
                List<String> parts = n.text.split(" ")
                if parts.length() >= 2 {
                    self.emit("static " + self.ctype(parts.get(0)) + " " + parts.get(1) + ";")
                }
            }
            i = i + 1
        }
        self.emit("")
        i = 0
        while i < self.lambdas.length() {
            self.emit(self.lambdaProto(i))
            if i < self.lambdaModes.length() {
                if self.lambdaModes.get(i) == "lock" {
                    self.emit(self.lockAdapterProto(i))
                } else if self.lambdaModes.get(i) == "task" {
                    self.emit(self.taskAdapterProto(i))
                }
            }
            i = i + 1
        }
        self.emit("")
        i = 0
        while i < self.program.kids.length() {
            AstNode n = self.program.kids.get(i)
            if n.kind == "Func" && !hasTypeParams(n) {
                self.emit(self.funcProto(n))
            }
            i = i + 1
        }
        // Protocol dispatch prototypes must precede any call site; the
        // definitions are emitted after class bodies.
        i = 0
        while i < self.program.kids.length() {
            AstNode p = self.program.kids.get(i)
            if p.kind == "Protocol" {
                Int pi = 0
                while pi < p.kids.length() {
                    AstNode sig = p.kids.get(pi)
                    if sig.kind == "Sig" {
                        String rt = self.protoRet(p.text, sig.text)
                        List<AstNode> pps = self.protoParams(p.text, sig.text)
                        String fsig = "static " + self.ctype(rt) + " xn_proto_" + p.text + "_" + sig.text + "(void *xn_obj"
                        Int ai = 0
                        while ai < pps.length() {
                            List<String> pp = pps.get(ai).text.split(" ")
                            if pp.length() >= 2 {
                                fsig = fsig + ", " + self.ctype(pp.get(0)) + " " + pp.get(1)
                            }
                            ai = ai + 1
                        }
                        fsig = fsig + ");"
                        self.emit(fsig)
                    }
                    pi = pi + 1
                }
            }
            i = i + 1
        }
        self.emit("")
        i = 0
        while i < self.program.kids.length() && !self.hasError() {
            AstNode n = self.program.kids.get(i)
            if n.kind == "Enum" {
                Int j = 0
                while j < n.kids.length() {
                    AstNode it = n.kids.get(j)
                    if it.kind == "EnumItem" {
                        if self.isDataEnum(n.text) {
                            self.emit("static xn_Cls_" + n.text + " *xn_enum_" + n.text + "_" + it.text + ";")
                        } else {
                            self.emit("static const int64_t xn_enum_" + n.text + "_" + it.text + " = " + str(self.enumValue(n.text, it.text)) + ";")
                        }
                    }
                    j = j + 1
                }
            }
            if (n.kind == "Class" || n.kind == "Struct" || (n.kind == "Enum" && self.isDataEnum(n.text))) && !hasTypeParams(n) {
                self.genClass(n, true)
            }
            i = i + 1
        }
        i = 0
        while i < self.program.kids.length() && !self.hasError() {
            AstNode n = self.program.kids.get(i)
            if (n.kind == "Class" || n.kind == "Struct" || (n.kind == "Enum" && self.isDataEnum(n.text))) && !hasTypeParams(n) {
                self.genClass(n, false)
            }
            i = i + 1
        }
        i = 0
        while i < self.program.kids.length() {
            AstNode p = self.program.kids.get(i)
            if p.kind == "Protocol" {
                Int si = 0
                while si < p.kids.length() {
                    AstNode sig = p.kids.get(si)
                    if sig.kind == "Sig" {
                        String rt = self.protoRet(p.text, sig.text)
                        List<AstNode> pps = self.protoParams(p.text, sig.text)
                        String fsig = "static " + self.ctype(rt) + " xn_proto_" + p.text + "_" + sig.text + "(void *xn_obj"
                        Int pi = 0
                        while pi < pps.length() {
                            List<String> pp = pps.get(pi).text.split(" ")
                            if pp.length() >= 2 {
                                fsig = fsig + ", " + self.ctype(pp.get(0)) + " " + pp.get(1)
                            }
                            pi = pi + 1
                        }
                        fsig = fsig + ") {"
                        self.emit(fsig)
                        Int ci = 0
                        while ci < self.program.kids.length() {
                            AstNode c = self.program.kids.get(ci)
                            if (c.kind == "Class" || c.kind == "Struct") && !hasTypeParams(c) {
                                Bool impl = false
                                Int ck = 0
                                while ck < c.kids.length() {
                                    if c.kids.get(ck).kind == "Implements" && c.kids.get(ck).text == p.text {
                                        impl = true
                                    }
                                    ck = ck + 1
                                }
                                if impl {
                                    String call = "return xn_Cls_" + c.text + "_" + sig.text + "((xn_Cls_" + c.text + " *)xn_obj"
                                    Int ai = 0
                                    while ai < pps.length() {
                                        List<String> pp = pps.get(ai).text.split(" ")
                                        if pp.length() >= 2 {
                                            call = call + ", " + pp.get(1)
                                        }
                                        ai = ai + 1
                                    }
                                    call = call + ");"
                                    self.emit("  if (((rt_header *)xn_obj)->type == &RT_TYPE_XN_" + c.text + ") " + call)
                                }
                            }
                            ci = ci + 1
                        }
                        if p.text == "Error" && sig.text == "kind" {
                            self.emit("  if (((rt_header *)xn_obj)->type == &RT_TYPE_XN_BUILTIN_ERROR) return ((xn_builtin_error *)xn_obj)->kind;")
                        }
                        if p.text == "Error" && sig.text == "describe" {
                            self.emit("  if (((rt_header *)xn_obj)->type == &RT_TYPE_XN_BUILTIN_ERROR) return ((xn_builtin_error *)xn_obj)->message;")
                        }
                        self.emit("  rt_fatal(\"protocol dispatch failed: " + p.text + "." + sig.text + "\");")
                        String protocolCType = self.ctype(rt)
                        if rt == "Unit" || rt == "void" || rt == "Void" {
                            self.emit("  return;")
                        } else if protocolCType == "xn_Result" {
                            self.emit("  return (xn_Result){ .ok = 0, .err = (void *)0 };")
                        } else if protocolCType == "xn_Result_Int_String" {
                            self.emit("  return (xn_Result_Int_String){ .ok = 0, .value = 0, .error = 0 };")
                        } else if protocolCType == "xn_closure" {
                            self.emit("  return (xn_closure){ .env = 0, .fn = 0 };")
                        } else {
                            self.emit("  return 0;")
                        }
                        self.emit("}")
                        self.emit("")
                    }
                    si = si + 1
                }
            }
            i = i + 1
        }
        i = 0
        while i < self.program.kids.length() {
            AstNode n = self.program.kids.get(i)
            if n.kind == "TopField" {
                List<String> parts = n.text.split(" ")
                if parts.length() >= 2 {
                    self.emit("static " + self.ctype(parts.get(0)) + " " + parts.get(1) + ";")
                }
            }
            i = i + 1
        }
        self.emit("")
        self.emitAnnotationRegistry()
        self.emit("static void xn_init_globals(void) {")
        i = 0
        while i < self.program.kids.length() {
            AstNode n = self.program.kids.get(i)
            if n.kind == "TopField" {
                List<String> parts = n.text.split(" ")
                if parts.length() >= 2 {
                    String ty = parts.get(0)
                    String name = parts.get(1)
                    String init = "0"
                    if ty == "String" {
                        init = "rt_string_from_c(\"\")"
                    }
                    if self.isFunctionType(ty) {
                        init = "(xn_closure){0, 0}"
                    }
                    if self.isArray(ty) {
                        init = self.arrayNew(ty, 4)
                    }
                    if n.kids.length() > 0 {
                        if self.isArray(ty) && n.kids.get(0).kind == "ArrayLit" {
                            AstNode lit = n.kids.get(0)
                            init = self.arrayNew(ty, lit.kids.length())
                        } else {
                            init = self.expr(n.kids.get(0))
                        }
                    }
                    self.emit("  " + name + " = " + init + ";")
                }
            }
            i = i + 1
        }
        i = 0
        while i < self.program.kids.length() {
            AstNode n = self.program.kids.get(i)
            if n.kind == "Enum" && self.isDataEnum(n.text) {
                Int j = 0
                while j < n.kids.length() {
                    AstNode it = n.kids.get(j)
                    if it.kind == "EnumItem" {
                        String args = ""
                        Int ai = 0
                        while ai < it.kids.length() {
                            if ai > 0 {
                                args = args + ", "
                            }
                            args = args + self.expr(it.kids.get(ai))
                            ai = ai + 1
                        }
                        self.emit("  xn_enum_" + n.text + "_" + it.text + " = xn_Cls_" + n.text + "_new(" + args + ");")
                    }
                    j = j + 1
                }
            }
            i = i + 1
        }
        self.emit("}")
        self.emit("")
        i = 0
        while i < self.program.kids.length() && !self.hasError() {
            AstNode n = self.program.kids.get(i)
            if n.kind == "Func" && !hasTypeParams(n) {
                self.func(n)
            }
            i = i + 1
        }
        i = 0
        while i < self.lambdas.length() && !self.hasError() {
            self.emitLambdaDef(i)
            if i < self.lambdaModes.length() {
                if self.lambdaModes.get(i) == "lock" {
                    self.emitLockAdapter(i)
                } else if self.lambdaModes.get(i) == "task" {
                    self.emitTaskAdapter(i)
                }
            }
            i = i + 1
        }
        Bool concretePair = false
        Int pairIdx = 0
        while pairIdx < self.program.kids.length() {
            AstNode pairNode = self.program.kids.get(pairIdx)
            if (pairNode.kind == "Class" || pairNode.kind == "Struct") && pairNode.text == "Pair" && !hasTypeParams(pairNode) {
                concretePair = true
            }
            pairIdx = pairIdx + 1
        }
        if concretePair {
            self.emit("static xn_arr_o *xn_map_s_i_entries(const xn_map_s_i *m) { xn_arr_o *out = xn_arr_o_new(m->len); for (size_t i = 0; i < m->len; i++) { xn_arr_o_push(out, (void *)xn_Cls_Pair_new(m->keys[i], m->vals[i])); } return out; }")
        }
        Bool concreteIntPair = false
        Int intPairIdx = 0
        while intPairIdx < self.program.kids.length() {
            AstNode intPairNode = self.program.kids.get(intPairIdx)
            if (intPairNode.kind == "Class" || intPairNode.kind == "Struct") && intPairNode.text == "IntPair" && !hasTypeParams(intPairNode) {
                concreteIntPair = true
            }
            intPairIdx = intPairIdx + 1
        }
        if concreteIntPair {
            self.emit("static xn_arr_o *xn_map_i_i_entries(const xn_map_i_i *m) { xn_arr_o *out = xn_arr_o_new(m->len); for (size_t i = 0; i < m->len; i++) { xn_arr_o_push(out, (void *)xn_Cls_IntPair_new(m->keys[i], m->vals[i])); } return out; }")
        }
        Int gmDef = 0
        while gmDef < self.genericMaps.length() {
            String gty = self.genericMaps.get(gmDef)
            String kty = self.mapKey(gty)
            String vty = self.mapValue(gty)
            String kac = self.arrayCName("List<" + kty + ">")
            String vac = self.arrayCName("List<" + vty + ">")
            self.emit("static " + kac + " *" + self.genericMapKeysName(gty) + "(const xn_map_g *m) { " + kac + " *out = " + kac + "_new(m->len); for (size_t i = 0; i < m->len; i++) { " + kac + "_push(out, " + self.decodeOf(kty, "m->keys[i]") + "); } return out; }")
            self.emit("static " + vac + " *" + self.genericMapValuesName(gty) + "(const xn_map_g *m) { " + vac + " *out = " + vac + "_new(m->len); for (size_t i = 0; i < m->len; i++) { " + vac + "_push(out, " + self.decodeOf(vty, "m->vals[i]") + "); } return out; }")
            String entryCls = self.entryClassName(kty, vty)
            if self.isClass(entryCls) {
                self.emit("static xn_arr_o *" + self.genericMapEntriesName(gty) + "(const xn_map_g *m) { xn_arr_o *out = xn_arr_o_new(m->len); for (size_t i = 0; i < m->len; i++) { xn_arr_o_push(out, (void *)xn_Cls_" + entryCls + "_new(" + self.decodeOf(kty, "m->keys[i]") + ", " + self.decodeOf(vty, "m->vals[i]") + ")); } return out; }")
            }
            gmDef = gmDef + 1
        }
        Bool mainArgs = false
        i = 0
        while i < self.program.kids.length() {
            AstNode n = self.program.kids.get(i)
            if n.kind == "Func" && n.text == "main" && self.paramsOf(n).length() > 0 {
                mainArgs = true
            }
            i = i + 1
        }
        if mainArgs {
            self.emit("int main(int argc, char **argv) {")
        } else {
            self.emit("int main(void) {")
        }
        self.emit("  xrt_runtime_init();")
        self.emit("  xn_init_globals();")
        Int wi = 0
        while wi < compilerWarnings.length() {
            String warning = compilerWarnings.get(wi)
            self.emit("  (void)xdkc_diagnose_rc(" + cStringLiteral(warning) + ", " + str(warning.length()) + ");")
            wi = wi + 1
        }
        if mainArgs {
            self.emit("  xn_arr_s *args = xn_arr_s_new(argc > 1 ? (size_t)(argc - 1) : 1);")
            self.emit("  for (int ai = 1; ai < argc; ai++) { xn_arr_s_push(args, rt_string_from_c(argv[ai])); }")
            self.emit("  int64_t xn_result = xn_main(args);")
        } else {
            self.emit("  int64_t xn_result = xn_main();")
        }
        self.emit("  rt_gc_collect_shutdown();")
        self.emit("  return (int)xn_result;")
        self.emit("}")
    }

    String text() {
        return self.lines.join("\n")
    }
}

static Int usage() {
    print("usage: mini --emit-c <entry.x> [-o out.c] | --check <entry.x> | --ast <entry.x> | --sema <entry.x> | --supports <entry.x> | --dump-annotations <entry.x> | --version")
    return 2
}

static String at(String s, Int i) {
    if i < 0 || i >= s.length() {
        return ""
    }
    return s.substring(i, 1)
}

static Bool starts(String s, Int i, String lit) {
    if i < 0 || i + lit.length() > s.length() {
        return false
    }
    return s.substring(i, lit.length()) == lit
}

static Bool isDigit(String c) {
    return c == "0" || c == "1" || c == "2" || c == "3" || c == "4" ||
        c == "5" || c == "6" || c == "7" || c == "8" || c == "9"
}
static Bool isHex(String c) {
    return isDigit(c) || c == "a" || c == "b" || c == "c" || c == "d" || c == "e" || c == "f" ||
        c == "A" || c == "B" || c == "C" || c == "D" || c == "E" || c == "F"
}

static Int hexValue(String c) {
    if c == "0" { return 0 }
    if c == "1" { return 1 }
    if c == "2" { return 2 }
    if c == "3" { return 3 }
    if c == "4" { return 4 }
    if c == "5" { return 5 }
    if c == "6" { return 6 }
    if c == "7" { return 7 }
    if c == "8" { return 8 }
    if c == "9" { return 9 }
    if c == "a" || c == "A" { return 10 }
    if c == "b" || c == "B" { return 11 }
    if c == "c" || c == "C" { return 12 }
    if c == "d" || c == "D" { return 13 }
    if c == "e" || c == "E" { return 14 }
    return 15
}

static Bool validScalar(Int value) {
    if value < 0 || value > 0x10FFFF {
        return false
    }
    if value >= 0xD800 && value <= 0xDFFF {
        return false
    }
    return true
}

// S1 §1.4.3：只接受表中的转义；未知转义、位数不足、越界标量都是词法错误。
static Bool validEscapeAt(String src, Int slash, Int limit) {
    if slash + 1 >= limit {
        return false
    }
    String e = at(src, slash + 1)
    if e == "n" || e == "r" || e == "t" || e == "0" ||
       e == "\\" || e == "'" || e == "\"" {
        return true
    }
    if e == "x" {
        return slash + 3 < limit && isHex(at(src, slash + 2)) && isHex(at(src, slash + 3))
    }
    if e == "u" {
        if slash + 2 < limit && at(src, slash + 2) == "{" {
            Int j = slash + 3
            Int digits = 0
            Int value = 0
            while j < limit && at(src, j) != "}" {
                String h = at(src, j)
                if !isHex(h) {
                    return false
                }
                value = value * 16 + hexValue(h)
                digits = digits + 1
                if digits > 6 {
                    return false
                }
                j = j + 1
            }
            if digits == 0 || j >= limit || at(src, j) != "}" {
                return false
            }
            return validScalar(value)
        }
        if slash + 5 >= limit {
            return false
        }
        Int value = 0
        Int k = slash + 2
        Int n = 0
        while n < 4 {
            String h = at(src, k)
            if !isHex(h) {
                return false
            }
            value = value * 16 + hexValue(h)
            k = k + 1
            n = n + 1
        }
        return validScalar(value)
    }
    return false
}

static Bool isLower(String c) {
    return c == "a" || c == "b" || c == "c" || c == "d" || c == "e" ||
        c == "f" || c == "g" || c == "h" || c == "i" || c == "j" ||
        c == "k" || c == "l" || c == "m" || c == "n" || c == "o" ||
        c == "p" || c == "q" || c == "r" || c == "s" || c == "t" ||
        c == "u" || c == "v" || c == "w" || c == "x" || c == "y" ||
        c == "z"
}

static Bool isUpper(String c) {
    return c == "A" || c == "B" || c == "C" || c == "D" || c == "E" ||
        c == "F" || c == "G" || c == "H" || c == "I" || c == "J" ||
        c == "K" || c == "L" || c == "M" || c == "N" || c == "O" ||
        c == "P" || c == "Q" || c == "R" || c == "S" || c == "T" ||
        c == "U" || c == "V" || c == "W" || c == "X" || c == "Y" ||
        c == "Z"
}

static Bool isIdentStart(String c) {
    return isLower(c) || isUpper(c) || c == "_"
}

static Bool isIdentPart(String c) {
    return isIdentStart(c) || isDigit(c)
}

static Bool isSpace(String c) {
    return c == " " || c == "\t" || c == "\r" || c == "\n"
}

static Bool isKeyword(String s) {
    return s == "package" || s == "import" || s == "static" || s == "final" ||
        s == "public" || s == "private" || s == "protected" || s == "class" ||
        s == "struct" || s == "enum" || s == "protocol" || s == "interface" ||
        s == "extends" || s == "implements" || s == "new" || s == "self" ||
        s == "super" || s == "this" || s == "return" || s == "if" || s == "else" ||
        s == "while" || s == "do" || s == "for" || s == "in" || s == "switch" ||
        s == "case" || s == "default" || s == "break" || s == "continue" ||
        s == "goto" || s == "try" || s == "catch" || s == "throw" || s == "defer" ||
        s == "errdefer" || s == "true" || s == "false" || s == "null" ||
        s == "is" || s == "as" || s == "void" || s == "factory" || s == "deinit"
}

// 把 raw string 的内容转成 C 字面量：保留反斜杠的“字面”语义。
static String cStringLiteral(String content) {
    String out = "\""
    Int i = 0
    while i < content.length() {
        String c = at(content, i)
        if c == "\\" {
            out = out + "\\\\"
        } else if c == "\"" {
            out = out + "\\\""
        } else if c == "\n" {
            out = out + "\\n"
        } else if c == "\r" {
            out = out + "\\r"
        } else if c == "\t" {
            out = out + "\\t"
        } else {
            out = out + c
        }
        i = i + 1
    }
    return out + "\""
}

// 普通字符串的 C 字面量规范化：把 \0 写成 \000，避免 C 把它和后续
// 八进制数字合并成一个字符。其他转义保持原样。
static String canonicalStringLiteral(String raw) {
    if raw.length() < 2 {
        return raw
    }
    String content = raw.substring(1, raw.length() - 2)
    String out = "\""
    Int i = 0
    while i < content.length() {
        String c = at(content, i)
        if c == "\\" {
            String e = at(content, i + 1)
            if e == "0" {
                out = out + "\\000"
            } else {
                out = out + "\\" + e
            }
            i = i + 2
        } else {
            out = out + c
            i = i + 1
        }
    }
    return out + "\""
}

static List<Token> lex(String src) {
    List<Token> tokens = []
    Int i = 0
    Int line = 1
    Int col = 1

    while i < src.length() {
        String c = at(src, i)
        String next = at(src, i + 1)

        if c == "\n" {
            i = i + 1
            line = line + 1
            col = 1
            continue
        }
        if isSpace(c) {
            i = i + 1
            col = col + 1
            continue
        }
        if c == "/" && next == "/" {
            i = i + 2
            col = col + 2
            while i < src.length() && at(src, i) != "\n" {
                i = i + 1
                col = col + 1
            }
            continue
        }
        if c == "/" && next == "*" {
            i = i + 2
            col = col + 2
            while i < src.length() && !(at(src, i) == "*" && at(src, i + 1) == "/") {
                if at(src, i) == "\n" {
                    line = line + 1
                    col = 1
                } else {
                    col = col + 1
                }
                i = i + 1
            }
            if i < src.length() {
                i = i + 2
                col = col + 2
            }
            continue
        }

        Int start = i
        Int startLine = line
        Int startCol = col

        if c == "r" && next == "\"" {
            Bool triple = starts(src, i, "r\"\"\"")
            i = i + 1
            col = col + 1
            Int contentStart = i
            Bool rawClosed = false
            if triple {
                i = i + 3
                col = col + 3
                contentStart = i
                while i < src.length() {
                    if starts(src, i, "\"\"\"") {
                        String content = src.substring(contentStart, i - contentStart)
                        tokens.push(new Token("string", cStringLiteral(content), startLine, startCol))
                        i = i + 3
                        col = col + 3
                        rawClosed = true
                        break
                    }
                    if at(src, i) == "\n" {
                        line = line + 1
                        col = 1
                    } else {
                        col = col + 1
                    }
                    i = i + 1
                }
            } else {
                i = i + 1
                col = col + 1
                contentStart = i
                while i < src.length() {
                    String d = at(src, i)
                    if d == "\"" {
                        String content = src.substring(contentStart, i - contentStart)
                        tokens.push(new Token("string", cStringLiteral(content), startLine, startCol))
                        i = i + 1
                        col = col + 1
                        rawClosed = true
                        break
                    }
                    if d == "\n" {
                        line = line + 1
                        col = 1
                    } else {
                        col = col + 1
                    }
                    i = i + 1
                }
            }
            if !rawClosed {
                tokens.push(new Token("error", "unterminated raw string", startLine, startCol))
                return tokens
            }
            continue
        }

        if isIdentStart(c) {
            i = i + 1
            col = col + 1
            while i < src.length() && isIdentPart(at(src, i)) {
                i = i + 1
                col = col + 1
            }
            String ident = src.substring(start, i - start)
            String kind = "ident"
            if isKeyword(ident) {
                kind = "kw"
            }
            tokens.push(new Token(kind, ident, startLine, startCol))
            continue
        }

        if isDigit(c) {
            if c == "0" && i + 1 < src.length() && (at(src, i + 1) == "x" || at(src, i + 1) == "X") {
                i = i + 2
                col = col + 2
                while i < src.length() && isHex(at(src, i)) {
                    i = i + 1
                    col = col + 1
                }
                if i < src.length() && (at(src, i) == "L" || at(src, i) == "l") {
                    String text = src.substring(start, i - start)
                    i = i + 1
                    col = col + 1
                    tokens.push(new Token("long", text, startLine, startCol))
                } else {
                    tokens.push(new Token("int", src.substring(start, i - start), startLine, startCol))
                }
                continue
            }
            i = i + 1
            col = col + 1
            while i < src.length() && isDigit(at(src, i)) {
                i = i + 1
                col = col + 1
            }
            Bool isDouble = false
            if i < src.length() && at(src, i) == "." && i + 1 < src.length() && isDigit(at(src, i + 1)) {
                isDouble = true
                i = i + 1
                col = col + 1
                while i < src.length() && isDigit(at(src, i)) {
                    i = i + 1
                    col = col + 1
                }
            }
            if isDouble {
                tokens.push(new Token("double", src.substring(start, i - start), startLine, startCol))
            } else if i < src.length() && (at(src, i) == "L" || at(src, i) == "l") {
                String text = src.substring(start, i - start)
                i = i + 1
                col = col + 1
                tokens.push(new Token("long", text, startLine, startCol))
            } else {
                tokens.push(new Token("int", src.substring(start, i - start), startLine, startCol))
            }
            continue
        }

        Bool interp = false
        if c == "$" && next == "\"" {
            interp = true
            i = i + 1
            col = col + 1
            c = "\""
            start = i
        }
        if c == "\"" {
            i = i + 1
            col = col + 1
            Bool closed = false
            while i < src.length() {
                String d = at(src, i)
                if d == "\\" {
                    if !validEscapeAt(src, i, src.length()) {
                        tokens.push(new Token("error", "invalid escape sequence", startLine, startCol))
                        return tokens
                    }
                    i = i + 2
                    col = col + 2
                    continue
                }
                if d == "\"" {
                    i = i + 1
                    col = col + 1
                    closed = true
                    break
                }
                if d == "\n" {
                    line = line + 1
                    col = 1
                } else {
                    col = col + 1
                }
                i = i + 1
            }
            if !closed {
                tokens.push(new Token("error", "unterminated string", startLine, startCol))
                return tokens
            }
            if interp {
                tokens.push(new Token("interp", src.substring(start, i - start), startLine, startCol))
            } else {
                tokens.push(new Token("string", canonicalStringLiteral(src.substring(start, i - start)), startLine, startCol))
            }
            continue
        }

        if c == "'" {
            i = i + 1
            col = col + 1
            Bool closed = false
            while i < src.length() {
                String d = at(src, i)
                if d == "\\" {
                    if !validEscapeAt(src, i, src.length()) {
                        tokens.push(new Token("error", "invalid escape sequence", startLine, startCol))
                        return tokens
                    }
                    i = i + 2
                    col = col + 2
                    continue
                }
                if d == "'" {
                    i = i + 1
                    col = col + 1
                    closed = true
                    break
                }
                if d == "\n" {
                    line = line + 1
                    col = 1
                } else {
                    col = col + 1
                }
                i = i + 1
            }
            if !closed {
                tokens.push(new Token("error", "unterminated char", startLine, startCol))
                return tokens
            }
            tokens.push(new Token("char", src.substring(start, i - start), startLine, startCol))
            continue
        }

        String op = c
        if starts(src, i, "==") || starts(src, i, "!=") ||
            starts(src, i, "<=") || starts(src, i, ">=") ||
            starts(src, i, "<<") ||
            starts(src, i, "&&") || starts(src, i, "||") ||
            starts(src, i, "->") || starts(src, i, "=>") ||
            starts(src, i, "::") || starts(src, i, "..") ||
            starts(src, i, "+=") || starts(src, i, "-=") ||
            starts(src, i, "*=") || starts(src, i, "/=") ||
            starts(src, i, "++") || starts(src, i, "--") {
            op = src.substring(i, 2)
            i = i + 2
            col = col + 2
        } else if c == "(" || c == ")" || c == "{" || c == "}" ||
            c == "[" || c == "]" || c == "," || c == ";" || c == ":" ||
            c == "." || c == "+" || c == "-" || c == "*" || c == "/" ||
            c == "%" || c == "=" || c == "<" || c == ">" || c == "!" ||
            c == "&" || c == "|" || c == "^" || c == "?" || c == "@" {
            i = i + 1
            col = col + 1
        } else {
            tokens.push(new Token("error", "unexpected character: " + c, startLine, startCol))
            return tokens
        }
        tokens.push(new Token("punct", op, startLine, startCol))
    }

    tokens.push(new Token("eof", "", line, col))
    return tokens
}

static Bool hasTypeParams(AstNode fn) {
    Int i = 0
    while i < fn.kids.length() {
        if fn.kids.get(i).kind == "TypeParams" {
            return true
        }
        i = i + 1
    }
    return false
}

// 类型列表按顶层逗号拆分：`List<Int>,Bool(Int,Int)` → 两段，而非四段。
static List<String> splitTop(String s) {
    List<String> res = []
    String cur = ""
    Int depth = 0
    Int i = 0
    while i < s.length() {
        String c = s.substring(i, 1)
        if c == "<" || c == "(" || c == "[" || c == "{" {
            depth = depth + 1
        } else if c == ">" || c == ")" || c == "]" || c == "}" {
            depth = depth - 1
        }
        if c == "," && depth == 0 {
            res.push(cur)
            cur = ""
        } else {
            cur = cur + c
        }
        i = i + 1
    }
    if cur != "" {
        res.push(cur)
    }
    return res
}

static Int dumpTokens(List<Token> ts, String path) {
    Int i = 0
    while i < ts.length() {
        Token t = ts.get(i)
        if t.kind == "error" {
            print(path + ":" + str(t.line) + ":" + str(t.col) + ": " + t.text)
            return 1
        }
        print(t.kind + "\t" + t.text + "\t" + str(t.line) + ":" + str(t.col))
        i = i + 1
    }
    return 0
}

static Int ffiIndex(String name) {
    Int i = 0
    while i < ffiNames.length() {
        if ffiNames.get(i) == name {
            return i
        }
        i = i + 1
    }
    return -1
}

static String ffiRet(String name) {
    Int i = ffiIndex(name)
    if i >= 0 {
        return ffiRets.get(i)
    }
    return "Any"
}

static String ffiCName(String name) {
    Int i = ffiIndex(name)
    if i >= 0 {
        return ffiCNames.get(i)
    }
    return name
}

static Void loadProject(String path) {
    if path == "" {
        return
    }
    String src = readFile(path)
    if src.length() == 0 {
        return
    }
    List<String> lines = src.split("\n")
    Int i = 0
    while i < lines.length() {
        String line = lines.get(i)
        if line.length() > 2 && line.substring(0, 2) == "E|" {
            List<String> f = line.split("|")
            if f.length() >= 6 && ffiIndex(f.get(2)) < 0 {
                ffiNames.push(f.get(2))
                ffiCNames.push(f.get(3))
                ffiRets.push(f.get(5))
                if f.length() >= 10 {
                    ffiParamSpecs.push(f.get(9))
                } else {
                    ffiParamSpecs.push("")
                }
                if f.length() >= 8 {
                    ffiErrParams.push(f.get(6))
                    ffiErrRets.push(f.get(7))
                } else {
                    ffiErrParams.push("")
                    ffiErrRets.push("")
                }
            }
        }
        i = i + 1
    }
}

static Int lastDot(String s) {
    Int i = 0
    Int found = -1
    while i < s.length() {
        if s.substring(i, 1) == "." {
            found = i
        }
        i = i + 1
    }
    return found
}

static String localImportFile(String pkg) {
    String rel = pkg.replace(".", "/") + ".x"
    String path = loadBaseDir + "/" + rel
    if readFile(path).length() > 0 { return path }
    return ""
}

static String xdkFile(String pkg) {
    if pkg == "xdk.annotations" || pkg.startsWith("xdk.annotations.") {
        return "annotations/Annotations.x"
    }
    if pkg == "xdk.errors" || pkg.startsWith("xdk.errors.") {
        return "core/errors/Errors.x"
    }
    if pkg == "xdk.meta" || pkg.startsWith("xdk.meta.") {
        return "core/meta/Meta.x"
    }
    if pkg == "xdk.runtime" || pkg.startsWith("xdk.runtime.") {
        return "core/runtime/Runtime.x"
    }
    if pkg == "xdk.math" || pkg.startsWith("xdk.math.") {
        return "core/math/Math.x"
    }
    if pkg == "xdk.collections" || pkg.startsWith("xdk.collections.") {
        return "core/collections/Collections.x"
    }
    if pkg == "xdk.bytes" || pkg.startsWith("xdk.bytes.") {
        return "core/bytes/Bytes.x"
    }
    if pkg == "xdk.io" || pkg.startsWith("xdk.io.") {
        return "io/IO.x"
    }
    if pkg == "xdk.fs" || pkg.startsWith("xdk.fs.") {
        return "fs/FS.x"
    }
    if pkg == "xdk.sync" || pkg.startsWith("xdk.sync.") {
        return "concurrent/sync/Sync.x"
    }
    if pkg == "xdk.tasks" || pkg.startsWith("xdk.tasks.") {
        return "concurrent/tasks/Tasks.x"
    }
    if pkg == "xdk.execution" || pkg.startsWith("xdk.execution.") {
        return "execution/Execution.x"
    }
    if pkg == "xdk.log" || pkg.startsWith("xdk.log.") {
        return "log/Log.x"
    }
    if pkg == "xdk.config" || pkg.startsWith("xdk.config.") {
        return "config/Config.x"
    }
    if pkg == "xdk.codec" || pkg.startsWith("xdk.codec.") {
        return "codec/Codec.x"
    }
    if pkg == "xdk.validate" || pkg.startsWith("xdk.validate.") {
        return "validate/Validate.x"
    }
    if pkg == "xdk.cli" || pkg.startsWith("xdk.cli.") {
        return "cli/Cli.x"
    }
    if pkg == "xdk.time" || pkg.startsWith("xdk.time.") {
        return "core/time/Time.x"
    }
    if pkg == "xdk.text" || pkg.startsWith("xdk.text.") {
        return "text/full/Text.x"
    }
    if pkg == "xdk.sys" || pkg.startsWith("xdk.sys.") {
        if xdkFullSource {
            return "io/system/Sys.x"
        }
        return "io/base/Sys.x"
    }
    if pkg == "xdk.functional" || pkg.startsWith("xdk.functional.") {
        return "functional/Functional.x"
    }
    if pkg == "xdk.graph" || pkg.startsWith("xdk.graph.") {
        return "graph/Graph.x"
    }
    if pkg == "xdk.stats" || pkg.startsWith("xdk.stats.") {
        return "stats/Stats.x"
    }
    if pkg == "xdk.net.uri" || pkg.startsWith("xdk.net.uri.") {
        return "net/uri/Uri.x"
    }
    if pkg == "xdk.db" || pkg.startsWith("xdk.db.") {
        return "db/Db.x"
    }
    if pkg == "xdk.sql" || pkg.startsWith("xdk.sql.") {
        return "sql/Sql.x"
    }
    if pkg == "xdk.net.http" || pkg.startsWith("xdk.net.http.") {
        return "net/http/Http.x"
    }
    if pkg == "xdk.resilience" || pkg.startsWith("xdk.resilience.") {
        return "resilience/Resilience.x"
    }
    if pkg == "xdk.cache" || pkg.startsWith("xdk.cache.") {
        return "cache/Cache.x"
    }
    if pkg == "xdk.audit" || pkg.startsWith("xdk.audit.") {
        return "audit/Audit.x"
    }
    if pkg == "xdk.test" || pkg.startsWith("xdk.test.") {
        return "test/Test.x"
    }
    if pkg == "xdk.metrics" || pkg.startsWith("xdk.metrics.") {
        return "metrics/Metrics.x"
    }
    if pkg == "xdk.trace" || pkg.startsWith("xdk.trace.") {
        return "trace/Trace.x"
    }
    if pkg == "xdk.crypto" || pkg.startsWith("xdk.crypto.") {
        return "crypto/Crypto.x"
    }
    if pkg == "xdk.jwt" || pkg.startsWith("xdk.jwt.") {
        return "jwt/Jwt.x"
    }
    if pkg == "xdk.random" || pkg.startsWith("xdk.random.") {
        return "random/Random.x"
    }
    if pkg == "xdk.compress" || pkg.startsWith("xdk.compress.") {
        return "compress/Compress.x"
    }
    if pkg == "xdk.toml" || pkg.startsWith("xdk.toml.") {
        return "toml/Toml.x"
    }
    if pkg == "xdk.xml" || pkg.startsWith("xdk.xml.") {
        return "xml/Xml.x"
    }
    if pkg == "xdk.yaml" || pkg.startsWith("xdk.yaml.") {
        return "yaml/Yaml.x"
    }
    if pkg == "xdk.uuid" || pkg.startsWith("xdk.uuid.") {
        return "uuid/Uuid.x"
    }
    if pkg == "xdk.auth" || pkg.startsWith("xdk.auth.") {
        return "auth/AuthCore.x"
    }
    if pkg == "xdk.net.mime" || pkg.startsWith("xdk.net.mime.") {
        return "net/mime/Mime.x"
    }
    if pkg == "xdk.net.websocket" || pkg.startsWith("xdk.net.websocket.") {
        return "websocket/WebSocket.x"
    }
    if pkg == "xdk.net.service" || pkg.startsWith("xdk.net.service.") {
        return "net/service/Service.x"
    }
    if pkg == "xdk.os.cpu" {
        return "os/cpu/Cpu.x"
    }
    if pkg == "xdk.os.memory" {
        return "os/memory/Memory.x"
    }
    if pkg == "xdk.os.storage" {
        return "os/storage/Storage.x"
    }
    if pkg == "xdk.queue" {
        return "queue/Queue.x"
    }
    if pkg == "xdk.schedule" {
        return "schedule/Schedule.x"
    }
    if pkg == "xdk.event" {
        return "event/Event.x"
    }
    if pkg == "xdk.terminal" {
        return "terminal/Terminal.x"
    }
    if pkg == "xdk.i18n" {
        return "i18n/I18n.x"
    }
    if pkg == "xdk.numerics" {
        return "numerics/Numerics.x"
    }
    if pkg == "xdk.jsonrpc" {
        return "jsonrpc/JsonRpc.x"
    }
    if pkg == "xdk.mcp" {
        return "mcp/Mcp.x"
    }
    if pkg == "xdk.api" {
        return "api/Api.x"
    }
    if pkg == "xdk.ml" {
        return "ml/Ml.x"
    }
    if pkg == "xdk.agent" {
        return "agent/Agent.x"
    }
    if pkg == "xdk.embedded" {
        return "embedded/Embedded.x"
    }
    if pkg == "xdk.accel" || pkg.startsWith("xdk.accel.") {
        return "accel/Accel.x"
    }
    if pkg == "xdk.os" {
        return "os/Os.x"
    }
    if pkg == "xdk.net" {
        return "net/Net.x"
    }
    if pkg == "xdk.tensor" || pkg.startsWith("xdk.tensor.") {
        return "tensor/Tensor.x"
    }
    if pkg == "xdk.linalg" || pkg.startsWith("xdk.linalg.") {
        return "linalg/Linalg.x"
    }
    if pkg == "xdk.geo" || pkg.startsWith("xdk.geo.") {
        return "geo/Geo.x"
    }
    return ""
}

static Bool endsWithX(String s) {
    return s.length() >= 2 && s.substring(s.length() - 2, 2) == ".x"
}

static String dirName(String path) {
    Int i = path.length() - 1
    while i >= 0 {
        if path.substring(i, 1) == "/" {
            return path.substring(0, i)
        }
        i = i - 1
    }
    return "."
}

static Bool loaded(String path) {
    Int i = 0
    while i < loadedFiles.length() {
        if loadedFiles.get(i) == path {
            return true
        }
        i = i + 1
    }
    return false
}

static String packageNameOf(AstNode program) {
    Int i = 0
    while i < program.kids.length() {
        AstNode n = program.kids.get(i)
        if n.kind == "Package" { return n.text }
        i = i + 1
    }
    return ""
}

static String declPackageOf(AstNode n) {
    if n.packageName != "" { return n.packageName }
    Int i = 0
    while i < unitDeclNodes.length() {
        if unitDeclNodes.get(i) == n { return unitDeclPkgs.get(i) }
        i = i + 1
    }
    return rootPackageName
}

static Void mergeDecls(AstNode program, AstNode parsed) {
    String pkg = packageNameOf(parsed)
    Int i = 0
    while i < parsed.kids.length() {
        AstNode d = parsed.kids.get(i)
        if d.kind == "Import" {
            unitImportOwners.push(pkg)
            unitImportPkgs.push(d.text)
        }
        if d.kind != "Package" && d.kind != "Import" {
            d.packageName = pkg
            unitDeclNodes.push(d)
            unitDeclPkgs.push(pkg)
            program.add(d)
        }
        i = i + 1
    }
}

static Void loadUnit(String path, AstNode program) {
    if loaded(path) {
        return
    }
    loadedFiles.push(path)
    String isrc = readFile(path)
    if isrc.length() == 0 {
        return
    }
    Parser ip = new Parser(lex(isrc))
    AstNode iprogram = ip.parse()
    if ip.hasError() {
        return
    }
    Int ii = 0
    while ii < iprogram.kids.length() {
        AstNode idep = iprogram.kids.get(ii)
        if idep.kind == "Import" {
            String drel = xdkFile(idep.text)
            if drel != "" {
                loadUnit(loadRoot + "/" + drel, program)
            } else {
                String dlocal = localImportFile(idep.text)
                if dlocal != "" { loadUnit(dlocal, program) }
            }
        }
        ii = ii + 1
    }
    mergeDecls(program, iprogram)
    String dir = dirName(path)
    String names = listFiles(dir)
    List<String> files = names.split("\n")
    Int i = 0
    while i < files.length() {
        String name = files.get(i)
        if name != "" && endsWithX(name) {
            String p2 = dir + "/" + name
            if !loaded(p2) && p2 != path {
                loadUnit(p2, program)
            }
        }
        i = i + 1
    }
}

static Void loadSiblings(String path, AstNode program) {
    String dir = dirName(path)
    String names = listFiles(dir)
    List<String> files = names.split("\n")
    Int i = 0
    while i < files.length() {
        String name = files.get(i)
        if name != "" && endsWithX(name) {
            String p2 = dir + "/" + name
            if p2 != path && !loaded(p2) {
                loadUnit(p2, program)
            }
        }
        i = i + 1
    }
}

static String simpleTypeUseName(String name) {
    Int last = -1
    Int i = 0
    while i < name.length() {
        if name.substring(i, 1) == "." { last = i }
        i = i + 1
    }
    if last >= 0 { return name.substring(last + 1, name.length() - last - 1) }
    return name
}

static String targetPath(AstNode n) {
    if n.kind == "Name" { return n.text }
    if n.kind == "Member" && n.kids.length() > 0 {
        String b = targetPath(n.kids.get(0))
        if b == "" { return n.text }
        return b + "." + n.text
    }
    return n.text
}

static List<String> annotationTargetSet(AstNode program, String useText) {
    List<String> targets = []
    String simple = simpleTypeUseName(useText)
    Int i = 0
    while i < program.kids.length() {
        AstNode d = program.kids.get(i)
        if d.kind == "AnnotationDecl" && d.text == simple {
            Int j = 0
            while j < d.annotations.length() {
                AstNode use = d.annotations.get(j)
                if simpleTypeUseName(use.text) == "Target" {
                    Int k = 0
                    while k < use.kids.length() {
                        AstNode arg = use.kids.get(k)
                        if arg.kids.length() > 0 {
                            String p = targetPath(arg.kids.get(0))
                            if p != "" { targets.push(simpleTypeUseName(p)) }
                        }
                        k = k + 1
                    }
                }
                j = j + 1
            }
            return targets
        }
        i = i + 1
    }
    return targets
}

static Bool typeUsePosition(AstNode n) {
    return n.kind == "Field" || n.kind == "Param" || n.kind == "Ret" ||
        n.kind == "Local" || n.kind == "Method" || n.kind == "Func" || n.kind == "Sig"
}

static Void splitTypeUseAnnotationsIn(AstNode n, AstNode program) {
    if n.annotations.length() > 0 {
        List<AstNode> keep = []
        Int i = 0
        while i < n.annotations.length() {
            AstNode use = n.annotations.get(i)
            List<String> targets = annotationTargetSet(program, use.text)
            Bool hasTypeUse = false
            Int t = 0
            while t < targets.length() {
                if targets.get(t) == "TypeUse" { hasTypeUse = true }
                t = t + 1
            }
            if hasTypeUse && targets.length() == 1 {
                if typeUsePosition(n) {
                    n.typeAnnotations.push(use)
                } else {
                    keep.push(use)
                }
            } else if hasTypeUse && targets.length() > 1 {
                if typeUsePosition(n) {
                    use.annotationError = "ambiguous annotation @" + use.text + ": TypeUse and declaration targets; split it or remove one target"
                }
                keep.push(use)
            } else {
                keep.push(use)
            }
            i = i + 1
        }
        n.annotations = keep
    }
    Int k = 0
    while k < n.kids.length() {
        splitTypeUseAnnotationsIn(n.kids.get(k), program)
        k = k + 1
    }
}

static Void splitTypeUseAnnotations(AstNode program) {
    Int i = 0
    while i < program.kids.length() {
        AstNode n = program.kids.get(i)
        if n.kind != "Package" && n.kind != "Import" {
            splitTypeUseAnnotationsIn(n, program)
        }
        i = i + 1
    }
}

static String annotationCandidates(String simple) {
    String result = ""
    Int i = 0
    while i < unitDeclNodes.length() {
        AstNode n = unitDeclNodes.get(i)
        if n.kind == "AnnotationDecl" && n.text == simple {
            String p = unitDeclPkgs.get(i)
            Bool seen = false
            Int k = 0
            while k < i {
                AstNode old = unitDeclNodes.get(k)
                if old.kind == "AnnotationDecl" && old.text == simple && unitDeclPkgs.get(k) == p { seen = true; break }
                k = k + 1
            }
            if !seen {
                if result != "" { result = result + "," }
                result = result + p
            }
        }
        i = i + 1
    }
    return result
}

static Void resolveAnnotationUse(AstNode use, String ownerPkg) {
    if use.kind != "AnnotationUse" { return }
    if use.text.indexOf(".") >= 0 {
        use.resolvedAnnotationName = use.text
        return
    }
    String simple = use.text
    Int same = 0
    Int i = 0
    while i < unitDeclNodes.length() {
        AstNode n = unitDeclNodes.get(i)
        if n.kind == "AnnotationDecl" && n.text == simple && unitDeclPkgs.get(i) == ownerPkg {
            same = same + 1
            use.resolvedAnnotationName = ownerPkg + "." + simple
        }
        i = i + 1
    }
    if same > 0 { return }
    String hitPkg = ""
    Int hits = 0
    i = 0
    while i < unitImportOwners.length() {
        if unitImportOwners.get(i) == ownerPkg {
            Int j = 0
            while j < unitDeclNodes.length() {
                AstNode n = unitDeclNodes.get(j)
                if n.kind == "AnnotationDecl" && n.text == simple && unitDeclPkgs.get(j) == unitImportPkgs.get(i) {
                    hitPkg = unitImportPkgs.get(i)
                    hits = hits + 1
                }
                j = j + 1
            }
        }
        i = i + 1
    }
    if hits == 1 { use.resolvedAnnotationName = hitPkg + "." + simple; return }
    if hits > 1 {
        use.annotationError = "ambiguous annotation @" + simple + "; candidates: " + annotationCandidates(simple)
        return
    }
    String all = annotationCandidates(simple)
    if all.indexOf(",") < 0 && all != "" {
        use.resolvedAnnotationName = all + "." + simple
    } else if all != "" {
        use.annotationError = "ambiguous annotation @" + simple + "; candidates: " + all
    }
}

static Void resolveAnnotationTree(AstNode n, String ownerPkg) {
    if n.kind == "AnnotationUse" { resolveAnnotationUse(n, ownerPkg) }
    Int i = 0
    while i < n.annotations.length() {
        AstNode use = n.annotations.get(i)
        resolveAnnotationUse(use, ownerPkg)
        resolveAnnotationTree(use, ownerPkg)
        i = i + 1
    }
    i = 0
    while i < n.typeAnnotations.length() {
        AstNode use = n.typeAnnotations.get(i)
        resolveAnnotationUse(use, ownerPkg)
        resolveAnnotationTree(use, ownerPkg)
        i = i + 1
    }
    i = 0
    while i < n.kids.length() {
        resolveAnnotationTree(n.kids.get(i), ownerPkg)
        i = i + 1
    }
}

static Void resolveAnnotationUses(AstNode program) {
    Int i = 0
    while i < program.kids.length() {
        AstNode n = program.kids.get(i)
        if n.kind != "Package" && n.kind != "Import" {
            resolveAnnotationTree(n, declPackageOf(n))
        }
        i = i + 1
    }
}

String a8ErrorCode = ""
String a8ErrorMessage = ""
Int a8ErrorLine = 1
Int a8ErrorCol = 1

String a8SimpleName(String name) {
    Int last = -1
    Int i = 0
    while i < name.length() {
        if name.substring(i, 1) == "." { last = i }
        i = i + 1
    }
    if last >= 0 { return name.substring(last + 1, name.length() - last - 1) }
    return name
}

Bool a8Fail(String code, String message, AstNode n) {
    a8ErrorCode = code
    a8ErrorMessage = message
    a8ErrorLine = n.line
    a8ErrorCol = n.col
    return false
}

Bool a8HasAnno(AstNode cls, String name) {
    Int i = 0
    while i < cls.annotations.length() {
        AstNode use = cls.annotations.get(i)
        String useName = use.text
        if use.resolvedAnnotationName != "" { useName = use.resolvedAnnotationName }
        if a8SimpleName(useName) == name { return true }
        i = i + 1
    }
    return false
}

Void a8DropAnno(AstNode cls, String name) {
    List<AstNode> keep = []
    Int i = 0
    while i < cls.annotations.length() {
        AstNode use = cls.annotations.get(i)
        String useName = use.text
        if use.resolvedAnnotationName != "" { useName = use.resolvedAnnotationName }
        if a8SimpleName(useName) != name { keep.push(use) }
        i = i + 1
    }
    cls.annotations = keep
}

List<String> a8TypeParams(AstNode cls) {
    List<String> out = []
    Int i = 0
    while i < cls.kids.length() {
        AstNode k = cls.kids.get(i)
        if k.kind == "TypeParams" {
            Int j = 0
            while j < k.kids.length() {
                if k.kids.get(j).kind == "TypeParam" { out.push(k.kids.get(j).text) }
                j = j + 1
            }
        }
        i = i + 1
    }
    return out
}

String a8ClassType(AstNode cls) {
    List<String> tps = a8TypeParams(cls)
    if tps.length() == 0 { return cls.text }
    String joined = ""
    Int i = 0
    while i < tps.length() {
        if joined != "" { joined = joined + "," }
        joined = joined + tps.get(i)
        i = i + 1
    }
    return cls.text + "<" + joined + ">"
}

String a8Capitalize(String name) {
    Int start = 0
    while start < name.length() && name.substring(start, 1) == "_" { start = start + 1 }
    String base = name.substring(start, name.length() - start)
    if base == "" { return "With" }
    return base.substring(0, 1).toUpper() + base.substring(1, base.length() - 1)
}

Bool a8MethodExists(AstNode cls, String name) {
    Int i = 0
    while i < cls.kids.length() {
        AstNode k = cls.kids.get(i)
        if k.kind == "Method" && k.text == name { return true }
        i = i + 1
    }
    return false
}

AstNode a8Method(String name, String retType, AstNode cls) {
    AstNode m = new AstNode("Method", name, cls.line, cls.col)
    m.add(new AstNode("Ret", retType, cls.line, cls.col))
    m.add(new AstNode("Generated", "A8", cls.line, cls.col))
    return m
}

AstNode a8SelfField(String field) {
    AstNode mem = new AstNode("Member", field, 1, 1)
    mem.add(new AstNode("Name", "self", 1, 1))
    return mem
}

AstNode a8OtherField(String field) {
    AstNode mem = new AstNode("Member", field, 1, 1)
    mem.add(new AstNode("Name", "other", 1, 1))
    return mem
}

List<AstNode> a8InstanceFields(AstNode cls) {
    List<AstNode> out = []
    Int i = 0
    while i < cls.kids.length() {
        AstNode k = cls.kids.get(i)
        if k.kind == "Field" {
            Bool isStatic = false
            Int j = 0
            while j < k.kids.length() {
                if k.kids.get(j).kind == "Static" { isStatic = true }
                j = j + 1
            }
            if !isStatic { out.push(k) }
        }
        i = i + 1
    }
    return out
}

Bool a8IsFinalField(AstNode f) {
    return f.isFinalField
}

String a8FieldType(AstNode f) {
    List<String> parts = f.text.split(" ")
    if parts.length() >= 1 { return parts.get(0) }
    return f.text
}

String a8FieldName(AstNode f) {
    List<String> parts = f.text.split(" ")
    if parts.length() >= 2 { return parts.get(1) }
    return f.text
}

AstNode a8Ctor(AstNode cls) {
    Int i = 0
    while i < cls.kids.length() {
        if cls.kids.get(i).kind == "Ctor" { return cls.kids.get(i) }
        i = i + 1
    }
    return new AstNode("None", "", cls.line, cls.col)
}

Bool a8CtorMatches(AstNode cls, List<AstNode> fields) {
    AstNode ctor = a8Ctor(cls)
    if fields.length() == 0 { return true }
    if ctor.kind == "None" { return false }
    List<AstNode> ps = []
    Int i = 0
    while i < ctor.kids.length() {
        if ctor.kids.get(i).kind == "Param" { ps.push(ctor.kids.get(i)) }
        i = i + 1
    }
    if ps.length() != fields.length() { return false }
    i = 0
    while i < fields.length() {
        List<String> pp = ps.get(i).text.split(" ")
        if pp.length() < 1 || pp.get(0) != a8FieldType(fields.get(i)) { return false }
        i = i + 1
    }
    return true
}

AstNode a8EqualsMethod(AstNode cls, List<AstNode> fields) {
    String ct = a8ClassType(cls)
    AstNode m = a8Method("equals", "Bool", cls)
    m.add(new AstNode("Param", ct + " other", cls.line, cls.col))
    AstNode body = new AstNode("Block", "", cls.line, cls.col)
    AstNode notNull = new AstNode("Binary", "!=", cls.line, cls.col)
    notNull.add(new AstNode("Name", "other", cls.line, cls.col))
    notNull.add(new AstNode("Null", "", cls.line, cls.col))
    AstNode expr = notNull
    Int i = 0
    while i < fields.length() {
        AstNode eq = new AstNode("Binary", "==", cls.line, cls.col)
        eq.add(a8SelfField(a8FieldName(fields.get(i))))
        eq.add(a8OtherField(a8FieldName(fields.get(i))))
        AstNode both = new AstNode("Binary", "&&", cls.line, cls.col)
        both.add(expr)
        both.add(eq)
        expr = both
        i = i + 1
    }
    AstNode ret = new AstNode("Return", "", cls.line, cls.col)
    ret.add(expr)
    body.add(ret)
    m.add(body)
    return m
}

AstNode a8ToStringMethod(AstNode cls, List<AstNode> fields) {
    AstNode m = a8Method("toString", "String", cls)
    AstNode body = new AstNode("Block", "", cls.line, cls.col)
    AstNode expr = new AstNode("String", "\"" + cls.text + "(\"", cls.line, cls.col)
    Int i = 0
    while i < fields.length() {
        String fname = a8FieldName(fields.get(i))
        if i > 0 {
            AstNode sep = new AstNode("Binary", "+", cls.line, cls.col)
            sep.add(expr)
            sep.add(new AstNode("String", "\", \"", cls.line, cls.col))
            expr = sep
        }
        AstNode label = new AstNode("Binary", "+", cls.line, cls.col)
        label.add(expr)
        label.add(new AstNode("String", "\"" + fname + "=\"", cls.line, cls.col))
        expr = label
        AstNode call = new AstNode("Call", "str", cls.line, cls.col)
        call.add(a8SelfField(fname))
        AstNode val = new AstNode("Binary", "+", cls.line, cls.col)
        val.add(expr)
        val.add(call)
        expr = val
        i = i + 1
    }
    AstNode close = new AstNode("Binary", "+", cls.line, cls.col)
    close.add(expr)
    close.add(new AstNode("String", "\")\"", cls.line, cls.col))
    AstNode ret = new AstNode("Return", "", cls.line, cls.col)
    ret.add(close)
    body.add(ret)
    m.add(body)
    return m
}

AstNode a8CopyMethod(AstNode cls, List<AstNode> fields) {
    String ct = a8ClassType(cls)
    AstNode m = a8Method("copy", ct, cls)
    AstNode body = new AstNode("Block", "", cls.line, cls.col)
    AstNode nw = new AstNode("New", ct, cls.line, cls.col)
    Int i = 0
    while i < fields.length() {
        nw.add(a8SelfField(a8FieldName(fields.get(i))))
        i = i + 1
    }
    AstNode ret = new AstNode("Return", "", cls.line, cls.col)
    ret.add(nw)
    body.add(ret)
    m.add(body)
    return m
}

AstNode a8WithMethod(AstNode cls, AstNode field) {
    String ct = a8ClassType(cls)
    String fname = a8FieldName(field)
    AstNode m = a8Method("with" + a8Capitalize(fname), ct, cls)
    m.add(new AstNode("Param", a8FieldType(field) + " value", cls.line, cls.col))
    AstNode body = new AstNode("Block", "", cls.line, cls.col)
    AstNode local = new AstNode("Local", ct + " result", cls.line, cls.col)
    local.add(new AstNode("Call", "self.copy", cls.line, cls.col))
    body.add(local)
    AstNode set = new AstNode("Assign", "=", cls.line, cls.col)
    AstNode member = new AstNode("Member", fname, cls.line, cls.col)
    member.add(new AstNode("Name", "result", cls.line, cls.col))
    set.add(member)
    set.add(new AstNode("Name", "value", cls.line, cls.col))
    body.add(set)
    AstNode ret = new AstNode("Return", "", cls.line, cls.col)
    ret.add(new AstNode("Name", "result", cls.line, cls.col))
    body.add(ret)
    m.add(body)
    return m
}

Bool a8ClassExists(AstNode program, String name) {
    Int i = 0
    while i < program.kids.length() {
        AstNode n = program.kids.get(i)
        if (n.kind == "Class" || n.kind == "Struct" || n.kind == "Enum" || n.kind == "Protocol") &&
           n.text == name { return true }
        i = i + 1
    }
    return false
}

List<AstNode> a8CtorParams(AstNode cls) {
    List<AstNode> out = []
    AstNode ctor = a8Ctor(cls)
    if ctor.kind == "None" { return out }
    Int i = 0
    while i < ctor.kids.length() {
        if ctor.kids.get(i).kind == "Param" { out.push(ctor.kids.get(i)) }
        i = i + 1
    }
    return out
}

String a8ParamType(AstNode p) {
    List<String> parts = p.text.split(" ")
    if parts.length() >= 1 { return parts.get(0) }
    return p.text
}

String a8ParamName(AstNode p) {
    List<String> parts = p.text.split(" ")
    if parts.length() >= 2 { return parts.get(1) }
    return p.text
}

AstNode a8BuilderField(String ty, String name, AstNode cls) {
    return new AstNode("Field", ty + " " + name, cls.line, cls.col)
}

AstNode a8BuilderWith(AstNode builder, AstNode p, String fname, AstNode cls) {
    String bname = builder.text
    String pname = fname
    String cap = a8Capitalize(pname)
    AstNode m = a8Method("with" + cap, bname, cls)
    m.add(new AstNode("Param", a8ParamType(p) + " value", cls.line, cls.col))
    AstNode body = new AstNode("Block", "", cls.line, cls.col)
    AstNode set = new AstNode("Assign", "=", cls.line, cls.col)
    AstNode member = new AstNode("Member", "_" + pname, cls.line, cls.col)
    member.add(new AstNode("Name", "self", cls.line, cls.col))
    set.add(member)
    set.add(new AstNode("Name", "value", cls.line, cls.col))
    body.add(set)
    AstNode flag = new AstNode("Assign", "=", cls.line, cls.col)
    AstNode flagMember = new AstNode("Member", "_has" + cap, cls.line, cls.col)
    flagMember.add(new AstNode("Name", "self", cls.line, cls.col))
    flag.add(flagMember)
    flag.add(new AstNode("Bool", "true", cls.line, cls.col))
    body.add(flag)
    AstNode ret = new AstNode("Return", "", cls.line, cls.col)
    ret.add(new AstNode("Name", "self", cls.line, cls.col))
    body.add(ret)
    m.add(body)
    return m
}

AstNode a8BuilderBuild(AstNode builder, AstNode cls, List<AstNode> params, List<AstNode> fields) {
    AstNode m = a8Method("build", cls.text, cls)
    AstNode body = new AstNode("Block", "", cls.line, cls.col)
    Int i = 0
    while i < params.length() {
        String cap = a8Capitalize(a8FieldName(fields.get(i)))
        AstNode has = new AstNode("Member", "_has" + cap, cls.line, cls.col)
        has.add(new AstNode("Name", "self", cls.line, cls.col))
        AstNode cond = new AstNode("Unary", "!", cls.line, cls.col)
        cond.add(has)
        AstNode ifn = new AstNode("If", "", cls.line, cls.col)
        ifn.add(cond)
        AstNode block = new AstNode("Block", "", cls.line, cls.col)
        AstNode thr = new AstNode("Throw", "", cls.line, cls.col)
        thr.add(new AstNode("String", "\"" + builder.text + ".build: missing field " + a8FieldName(fields.get(i)) + "\"", cls.line, cls.col))
        block.add(thr)
        ifn.add(block)
        body.add(ifn)
        i = i + 1
    }
    AstNode nw = new AstNode("New", cls.text, cls.line, cls.col)
    i = 0
    while i < params.length() {
        AstNode mem = new AstNode("Member", "_" + a8FieldName(fields.get(i)), cls.line, cls.col)
        mem.add(new AstNode("Name", "self", cls.line, cls.col))
        nw.add(mem)
        i = i + 1
    }
    AstNode ret = new AstNode("Return", "", cls.line, cls.col)
    ret.add(nw)
    body.add(ret)
    m.add(body)
    return m
}

AstNode a8BuildBuilder(AstNode cls, List<AstNode> params, List<AstNode> fields) {
    String bname = cls.text + "Builder"
    AstNode b = new AstNode("Class", bname, cls.line, cls.col)
    b.packageName = cls.packageName
    b.add(new AstNode("Generated", "A8", cls.line, cls.col))
    Int i = 0
    while i < params.length() {
        b.add(a8BuilderField(a8ParamType(params.get(i)), "_" + a8FieldName(fields.get(i)), cls))
        b.add(a8BuilderField("Bool", "_has" + a8Capitalize(a8FieldName(fields.get(i))), cls))
        i = i + 1
    }
    AstNode ctor = new AstNode("Ctor", bname, cls.line, cls.col)
    ctor.add(new AstNode("Block", "", cls.line, cls.col))
    b.add(ctor)
    i = 0
    while i < params.length() {
        b.add(a8BuilderWith(b, params.get(i), a8FieldName(fields.get(i)), cls))
        i = i + 1
    }
    b.add(a8BuilderBuild(b, cls, params, fields))
    return b
}

Bool a8ListHas(List<String> items, String value) {
    Int i = 0
    while i < items.length() {
        if items.get(i) == value { return true }
        i = i + 1
    }
    return false
}

Bool a8FieldHasAnno(AstNode f, String name) {
    Int i = 0
    while i < f.annotations.length() {
        AstNode use = f.annotations.get(i)
        String useName = use.text
        if use.resolvedAnnotationName != "" { useName = use.resolvedAnnotationName }
        if a8SimpleName(useName) == name { return true }
        i = i + 1
    }
    return false
}

Void a8DropFieldAnno(AstNode f, String name) {
    List<AstNode> keep = []
    Int i = 0
    while i < f.annotations.length() {
        AstNode use = f.annotations.get(i)
        String useName = use.text
        if use.resolvedAnnotationName != "" { useName = use.resolvedAnnotationName }
        if a8SimpleName(useName) != name { keep.push(use) }
        i = i + 1
    }
    f.annotations = keep
}

AstNode a8FindClassIn(AstNode program, String name) {
    Int i = 0
    while i < program.kids.length() {
        AstNode n = program.kids.get(i)
        if n.kind == "Class" && n.text == name { return n }
        i = i + 1
    }
    return new AstNode("None", "", 1, 1)
}

String a8TypeBase(String ty) {
    Int p = ty.indexOf("<")
    if p > 0 { return ty.substring(0, p) }
    return ty
}

Bool a8MethodStatic(AstNode m) {
    Int i = 0
    while i < m.kids.length() {
        if m.kids.get(i).kind == "Static" { return true }
        i = i + 1
    }
    return false
}

AstNode a8DelegateMethod(AstNode host, AstNode field, AstNode target) {
    String fieldName = a8FieldName(field)
    String mname = target.text
    String ret = "Unit"
    Int i = 0
    while i < target.kids.length() {
        if target.kids.get(i).kind == "Ret" { ret = target.kids.get(i).text }
        i = i + 1
    }
    AstNode m = a8Method(mname, ret, host)
    AstNode call = new AstNode("MethodCall", mname, host.line, host.col)
    AstNode recv = new AstNode("Member", fieldName, host.line, host.col)
    recv.add(new AstNode("Name", "self", host.line, host.col))
    call.add(recv)
    i = 0
    while i < target.kids.length() {
        AstNode k = target.kids.get(i)
        if k.kind == "Param" {
            m.add(new AstNode("Param", k.text, k.line, k.col))
            List<String> pp = k.text.split(" ")
            if pp.length() >= 2 { call.add(new AstNode("Name", pp.get(1), k.line, k.col)) }
        }
        i = i + 1
    }
    AstNode body = new AstNode("Block", "", host.line, host.col)
    if ret == "Void" || ret == "Unit" {
        AstNode st = new AstNode("ExprStmt", "", host.line, host.col)
        st.add(call)
        body.add(st)
    } else {
        AstNode r = new AstNode("Return", "", host.line, host.col)
        r.add(call)
        body.add(r)
    }
    m.add(body)
    return m
}

protocol A8Processor {
    String name();
    Bool applies(AstNode cls);
    Bool process(AstNode cls, AstNode program);
}

class A8CoreProcessor implements A8Processor {
    String name() { return "core" }
    Bool applies(AstNode cls) {
        return a8HasAnno(cls, "Value") || a8HasAnno(cls, "Data") || a8HasAnno(cls, "Copy")
    }
    Bool process(AstNode cls, AstNode program) {
        Bool v = a8HasAnno(cls, "Value")
        Bool d = a8HasAnno(cls, "Data")
        Bool c = a8HasAnno(cls, "Copy")
        if cls.kind != "Class" {
            return a8Fail("AN0021", "@Value/@Data/@Copy/@Builder require a class", cls)
        }
        a8DropAnno(cls, "Value")
        a8DropAnno(cls, "Data")
        a8DropAnno(cls, "Copy")
        List<AstNode> fields = a8InstanceFields(cls)
        if v {
            Int i = 0
            while i < fields.length() {
                if !a8IsFinalField(fields.get(i)) {
                    return a8Fail("AN0021", "@Value requires all instance fields final", fields.get(i))
                }
                i = i + 1
            }
        }
        if (v || d) && !a8CtorMatches(cls, fields) {
            return a8Fail("AN0022", "constructor parameters must match field order and types", cls)
        }
        if v || d {
            if a8MethodExists(cls, "equals") || a8MethodExists(cls, "toString") || a8MethodExists(cls, "copy") {
                return a8Fail("AN0023", "generated method conflicts with existing method", cls)
            }
            cls.add(a8EqualsMethod(cls, fields))
            cls.add(a8ToStringMethod(cls, fields))
            cls.add(a8CopyMethod(cls, fields))
        }
        if c {
            if !a8CtorMatches(cls, fields) {
                return a8Fail("AN0022", "constructor parameters must match field order and types", cls)
            }
            if !v && !d {
                if a8MethodExists(cls, "copy") {
                    return a8Fail("AN0023", "generated copy conflicts with existing method", cls)
                }
            }
            Int i = 0
            while i < fields.length() {
                String wname = "with" + a8Capitalize(a8FieldName(fields.get(i)))
                if a8MethodExists(cls, wname) {
                    return a8Fail("AN0023", "generated method conflicts with existing method: " + wname, cls)
                }
                i = i + 1
            }
            if !v && !d { cls.add(a8CopyMethod(cls, fields)) }
            i = 0
            while i < fields.length() {
                cls.add(a8WithMethod(cls, fields.get(i)))
                i = i + 1
            }
        }
        return true
    }
}

class A8BuilderProcessor implements A8Processor {
    String name() { return "builder" }
    Bool applies(AstNode cls) { return a8HasAnno(cls, "Builder") }
    Bool process(AstNode cls, AstNode program) {
        if cls.kind != "Class" {
            return a8Fail("AN0021", "@Value/@Data/@Copy/@Builder require a class", cls)
        }
        a8DropAnno(cls, "Builder")
        List<AstNode> fields = a8InstanceFields(cls)
        if a8TypeParams(cls).length() > 0 {
            return a8Fail("AN0025", "generic @Builder is not supported yet", cls)
        }
        if !a8CtorMatches(cls, fields) {
            return a8Fail("AN0022", "constructor parameters must match field order and types", cls)
        }
        String bname = cls.text + "Builder"
        if a8ClassExists(program, bname) {
            return a8Fail("AN0024", "builder class already exists: " + bname, cls)
        }
        program.add(a8BuildBuilder(cls, a8CtorParams(cls), fields))
        return true
    }
}

class A8DelegateProcessor implements A8Processor {
    String name() { return "delegate" }
    Bool applies(AstNode cls) {
        Int i = 0
        while i < cls.kids.length() {
            if cls.kids.get(i).kind == "Field" && a8FieldHasAnno(cls.kids.get(i), "Delegate") {
                return true
            }
            i = i + 1
        }
        return false
    }
    Bool process(AstNode cls, AstNode program) {
        if cls.kind != "Class" {
            return a8Fail("AN0021", "@Value/@Data/@Copy/@Builder require a class", cls)
        }
        List<AstNode> fields = a8InstanceFields(cls)
        List<AstNode> delegateFields = []
        Int di = 0
        while di < fields.length() {
            AstNode f = fields.get(di)
            if a8FieldHasAnno(f, "Delegate") {
                a8DropFieldAnno(f, "Delegate")
                delegateFields.push(f)
            }
            di = di + 1
        }
        List<String> generated = []
        di = 0
        while di < delegateFields.length() {
            AstNode f = delegateFields.get(di)
            String targetName = a8TypeBase(a8FieldType(f))
            AstNode target = a8FindClassIn(program, targetName)
            if target.kind == "None" {
                return a8Fail("AN0027", "@Delegate target is not a class: " + targetName, f)
            }
            if a8TypeParams(target).length() > 0 || a8FieldType(f).indexOf("<") >= 0 {
                return a8Fail("AN0028", "@Delegate target must be non-generic class: " + targetName, f)
            }
            Int mi = 0
            while mi < target.kids.length() {
                AstNode tm = target.kids.get(mi)
                if tm.kind == "Method" && !a8MethodStatic(tm) {
                    String mname = tm.text
                    if a8MethodExists(cls, mname) || a8ListHas(generated, mname) {
                        return a8Fail("AN0026", "@Delegate method conflicts: " + mname, f)
                    }
                    generated.push(mname)
                    cls.add(a8DelegateMethod(cls, f, tm))
                }
                mi = mi + 1
            }
            di = di + 1
        }
        return true
    }
}

List<A8Processor> a8Processors() {
    List<A8Processor> out = []
    out.push(new A8CoreProcessor())
    out.push(new A8BuilderProcessor())
    out.push(new A8DelegateProcessor())
    return out
}

Bool expandA8Annotations(AstNode program) {
    List<A8Processor> processors = a8Processors()
    Int i = 0
    while i < program.kids.length() {
        AstNode n = program.kids.get(i)
        if n.kind == "Class" || n.kind == "Struct" || n.kind == "Enum" || n.kind == "Protocol" {
            Int pi = 0
            while pi < processors.length() {
                A8Processor p = processors.get(pi)
                if p.applies(n) {
                    if !p.process(n, program) { return false }
                }
                pi = pi + 1
            }
        }
        i = i + 1
    }
    return true
}

class IrValue {
    final String kind
    final String text
    final List<IrValue> children

    IrValue(String kind, String text) {
        self.kind = kind
        self.text = text
        self.children = []
    }

    Void add(IrValue child) { self.children.push(child) }

    String json() {
        String out = "{\"kind\":" + irQuote(self.kind) + ",\"text\":" + irQuote(self.text) + ",\"children\":["
        Int i = 0
        while i < self.children.length() {
            if i > 0 { out = out + "," }
            out = out + self.children.get(i).json()
            i = i + 1
        }
        return out + "]}"
    }
}

class IrField {
    final String name
    final String type
    final Bool required
    final IrValue defaultValue

    IrField(String name, String type, Bool required, IrValue defaultValue) {
        self.name = name
        self.type = type
        self.required = required
        self.defaultValue = defaultValue
    }

    String json() {
        String def = "null"
        if self.required == false { def = self.defaultValue.json() }
        return "{\"name\":" + irQuote(self.name) + ",\"type\":" + irQuote(self.type) +
            ",\"required\":" + irBool(self.required) + ",\"default\":" + def + "}"
    }
}

class IrDecl {
    final String fullName
    final String packageName
    final String simpleName
    final List<String> targets
    final String retention
    final Bool repeatable
    final List<IrField> fields
    final Int line
    final Int col
    final String owner
    final Int irVersion

    IrDecl(String fullName, String packageName, String simpleName,
           List<String> targets, String retention, Bool repeatable,
           List<IrField> fields, Int line, Int col, String owner, Int irVersion) {
        self.fullName = fullName
        self.packageName = packageName
        self.simpleName = simpleName
        self.targets = targets
        self.retention = retention
        self.repeatable = repeatable
        self.fields = fields
        self.line = line
        self.col = col
        self.owner = owner
        self.irVersion = irVersion
    }

    String json() {
        String out = "{\"fullName\":" + irQuote(self.fullName) + ",\"package\":" + irQuote(self.packageName) +
            ",\"simpleName\":" + irQuote(self.simpleName) + ",\"targets\":["
        Int i = 0
        while i < self.targets.length() {
            if i > 0 { out = out + "," }
            out = out + irQuote(self.targets.get(i))
            i = i + 1
        }
        out = out + "],\"retention\":" + irQuote(self.retention) + ",\"repeatable\":" + irBool(self.repeatable) +
            ",\"fields\":["
        i = 0
        while i < self.fields.length() {
            if i > 0 { out = out + "," }
            out = out + self.fields.get(i).json()
            i = i + 1
        }
        return out + "],\"line\":" + str(self.line) + ",\"col\":" + str(self.col) +
            ",\"owner\":" + irQuote(self.owner) + ",\"irVersion\":" + str(self.irVersion) + "}"
    }
}

class IrUse {
    final String name
    final String resolvedName
    final String target
    final String targetName
    final List<IrValue> args
    final Int line
    final Int col
    final Int repeatIndex

    IrUse(String name, String resolvedName, String target, String targetName,
          List<IrValue> args, Int line, Int col, Int repeatIndex) {
        self.name = name
        self.resolvedName = resolvedName
        self.target = target
        self.targetName = targetName
        self.args = args
        self.line = line
        self.col = col
        self.repeatIndex = repeatIndex
    }

    String json() {
        String out = "{\"name\":" + irQuote(self.name) + ",\"resolvedName\":" + irQuote(self.resolvedName) +
            ",\"target\":" + irQuote(self.target) + ",\"targetName\":" + irQuote(self.targetName) +
            ",\"arguments\":["
        Int i = 0
        while i < self.args.length() {
            if i > 0 { out = out + "," }
            out = out + self.args.get(i).json()
            i = i + 1
        }
        return out + "],\"line\":" + str(self.line) + ",\"col\":" + str(self.col) +
            ",\"repeatIndex\":" + str(self.repeatIndex) + "}"
    }
}

class IrParam {
    final String name
    final String type
    IrParam(String name, String type) { self.name = name; self.type = type }
    String json() { return "{\"name\":" + irQuote(self.name) + ",\"type\":" + irQuote(self.type) + "}" }
}

class IrFieldSym {
    final String name
    final String type
    final Bool isFinal
    final Bool isStatic
    final String visibility
    final Int line
    final Int col
    IrFieldSym(String name, String type, Bool isFinal, Bool isStatic, String visibility, Int line, Int col) {
        self.name = name; self.type = type; self.isFinal = isFinal; self.isStatic = isStatic
        self.visibility = visibility; self.line = line; self.col = col
    }
    String json() {
        return "{\"name\":" + irQuote(self.name) + ",\"type\":" + irQuote(self.type) +
            ",\"final\":" + irBool(self.isFinal) + ",\"static\":" + irBool(self.isStatic) +
            ",\"visibility\":" + irQuote(self.visibility) + ",\"line\":" + str(self.line) + ",\"col\":" + str(self.col) + "}"
    }
}

class IrMethodSym {
    final String name
    final String returnType
    final List<IrParam> params
    final Bool isStatic
    final String visibility
    final Int line
    final Int col
    IrMethodSym(String name, String returnType, List<IrParam> params, Bool isStatic, String visibility, Int line, Int col) {
        self.name = name; self.returnType = returnType; self.params = params
        self.isStatic = isStatic; self.visibility = visibility; self.line = line; self.col = col
    }
    String json() {
        String out = "{\"name\":" + irQuote(self.name) + ",\"return\":" + irQuote(self.returnType) + ",\"params\":["
        Int i = 0
        while i < self.params.length() {
            if i > 0 { out = out + "," }
            out = out + self.params.get(i).json()
            i = i + 1
        }
        return out + "],\"static\":" + irBool(self.isStatic) + ",\"visibility\":" + irQuote(self.visibility) +
            ",\"line\":" + str(self.line) + ",\"col\":" + str(self.col) + "}"
    }
}

class IrCtorSym {
    final List<IrParam> params
    final String visibility
    final Int line
    final Int col
    IrCtorSym(List<IrParam> params, String visibility, Int line, Int col) {
        self.params = params; self.visibility = visibility; self.line = line; self.col = col
    }
    String json() {
        String out = "{\"params\":["
        Int i = 0
        while i < self.params.length() {
            if i > 0 { out = out + "," }
            out = out + self.params.get(i).json()
            i = i + 1
        }
        return out + "],\"visibility\":" + irQuote(self.visibility) + ",\"line\":" + str(self.line) + ",\"col\":" + str(self.col) + "}"
    }
}

class IrTypeSym {
    final String kind
    final String fullName
    final String packageName
    final String simpleName
    final List<String> typeParams
    final String base
    final List<String> implementsNames
    final List<IrFieldSym> fields
    final List<IrMethodSym> methods
    final List<IrCtorSym> ctors
    final List<String> enumItems
    final Int line
    final Int col
    IrTypeSym(String kind, String fullName, String packageName, String simpleName,
              List<String> typeParams, String base, List<String> implementsNames,
              List<IrFieldSym> fields, List<IrMethodSym> methods, List<IrCtorSym> ctors,
              List<String> enumItems, Int line, Int col) {
        self.kind = kind; self.fullName = fullName; self.packageName = packageName; self.simpleName = simpleName
        self.typeParams = typeParams; self.base = base; self.implementsNames = implementsNames
        self.fields = fields; self.methods = methods; self.ctors = ctors; self.enumItems = enumItems
        self.line = line; self.col = col
    }
    String json() {
        String out = "{\"kind\":" + irQuote(self.kind) + ",\"fullName\":" + irQuote(self.fullName) +
            ",\"package\":" + irQuote(self.packageName) + ",\"simpleName\":" + irQuote(self.simpleName) + ",\"typeParams\":["
        Int i = 0
        while i < self.typeParams.length() {
            if i > 0 { out = out + "," }
            out = out + irQuote(self.typeParams.get(i))
            i = i + 1
        }
        out = out + "],\"base\":" + irQuote(self.base) + ",\"implements\":["
        i = 0
        while i < self.implementsNames.length() {
            if i > 0 { out = out + "," }
            out = out + irQuote(self.implementsNames.get(i))
            i = i + 1
        }
        out = out + "],\"fields\":["
        i = 0
        while i < self.fields.length() {
            if i > 0 { out = out + "," }
            out = out + self.fields.get(i).json()
            i = i + 1
        }
        out = out + "],\"methods\":["
        i = 0
        while i < self.methods.length() {
            if i > 0 { out = out + "," }
            out = out + self.methods.get(i).json()
            i = i + 1
        }
        out = out + "],\"ctors\":["
        i = 0
        while i < self.ctors.length() {
            if i > 0 { out = out + "," }
            out = out + self.ctors.get(i).json()
            i = i + 1
        }
        out = out + "],\"enumItems\":["
        i = 0
        while i < self.enumItems.length() {
            if i > 0 { out = out + "," }
            out = out + irQuote(self.enumItems.get(i))
            i = i + 1
        }
        return out + "],\"line\":" + str(self.line) + ",\"col\":" + str(self.col) + "}"
    }
}

class AnnotationIR {
    final List<IrDecl> declarations
    final List<IrUse> uses
    final List<IrTypeSym> types

    AnnotationIR() {
        self.declarations = []
        self.uses = []
        self.types = []
    }

    String json() {
        String out = "{\"irVersion\":2,\"declarations\":["
        Int i = 0
        while i < self.declarations.length() {
            if i > 0 { out = out + "," }
            out = out + self.declarations.get(i).json()
            i = i + 1
        }
        out = out + "],\"uses\":["
        i = 0
        while i < self.uses.length() {
            if i > 0 { out = out + "," }
            out = out + self.uses.get(i).json()
            i = i + 1
        }
        out = out + "],\"symbols\":{\"types\":["
        i = 0
        while i < self.types.length() {
            if i > 0 { out = out + "," }
            out = out + self.types.get(i).json()
            i = i + 1
        }
        return out + "]}}"
    }
}

String irQuote(String value) {
    String out = "\""
    Int i = 0
    while i < value.length() {
        String c = value.substring(i, 1)
        if c == "\\" { out = out + "\\\\" }
        else if c == "\"" { out = out + "\\\"" }
        else if c == "\n" { out = out + "\\n" }
        else if c == "\r" { out = out + "\\r" }
        else if c == "\t" { out = out + "\\t" }
        else { out = out + c }
        i = i + 1
    }
    return out + "\""
}

String irBool(Bool value) {
    if value { return "true" }
    return "false"
}

String irPath(AstNode n) {
    if n.kind == "Name" { return n.text }
    if n.kind == "Member" && n.kids.length() > 0 {
        String b = irPath(n.kids.get(0))
        if b == "" { return n.text }
        return b + "." + n.text
    }
    return n.text
}

List<String> irAllTargets() {
    List<String> r = []
    r.push("Package")
    r.push("Type")
    r.push("Annotation")
    r.push("TypeParameter")
    r.push("Field")
    r.push("Method")
    r.push("Constructor")
    r.push("Deinit")
    r.push("Parameter")
    r.push("TypeUse")
    r.push("EnumItem")
    return r
}

List<String> irDeclTargets() {
    List<String> r = []
    List<String> all = irAllTargets()
    Int i = 0
    while i < all.length() {
        if all.get(i) != "TypeUse" { r.push(all.get(i)) }
        i = i + 1
    }
    return r
}

AstNode irFindDecl(AstNode program, String name) {
    String simple = a8SimpleName(name)
    Int i = 0
    while i < program.kids.length() {
        AstNode n = program.kids.get(i)
        if n.kind == "AnnotationDecl" && n.text == simple { return n }
        i = i + 1
    }
    return new AstNode("None", "", 1, 1)
}

List<String> irFieldTypes(AstNode decl) {
    List<String> out = []
    if decl.kind == "None" { return out }
    Int i = 0
    while i < decl.kids.length() {
        AstNode f = decl.kids.get(i)
        if f.kind == "AnnotationField" {
            List<String> parts = f.text.split(" ")
            if parts.length() >= 1 { out.push(parts.get(0)) } else { out.push("") }
        }
        i = i + 1
    }
    return out
}

IrValue irValue(AstNode n, String expected) {
    if n.kind == "Bool" { return new IrValue("bool", n.text) }
    if n.kind == "Int" {
        if expected == "Long" { return new IrValue("long", n.text) }
        return new IrValue("int", n.text)
    }
    if n.kind == "Double" {
        if expected == "Float" { return new IrValue("float", n.text) }
        return new IrValue("double", n.text)
    }
    if n.kind == "String" {
        String text = n.text
        if text.length() >= 2 && text.substring(0, 1) == "\"" && text.substring(text.length() - 1, 1) == "\"" {
            text = text.substring(1, text.length() - 2)
        }
        return new IrValue("string", text)
    }
    if n.kind == "Char" { return new IrValue("char", n.text) }
    if n.kind == "Null" { return new IrValue("null", "") }
    if n.kind == "ArrayLit" {
        IrValue v = new IrValue("array", "")
        Int i = 0
        while i < n.kids.length() {
            String elem = expected
            if expected.length() > 2 && expected.substring(expected.length() - 2, 2) == "[]" {
                elem = expected.substring(0, expected.length() - 2)
            }
            v.add(irValue(n.kids.get(i), elem))
            i = i + 1
        }
        return v
    }
    if n.kind == "AnnotationUse" {
        IrValue v = new IrValue("annotation", a8SimpleName(n.text))
        AstNode d = irFindDecl(globalAnnotationProgram, n.text)
        List<String> fts = irFieldTypes(d)
        Int i = 0
        while i < n.kids.length() {
            AstNode arg = n.kids.get(i)
            if arg.kids.length() > 0 {
                String et = ""
                if i < fts.length() { et = fts.get(i) }
                v.add(irValue(arg.kids.get(0), et))
            }
            i = i + 1
        }
        return v
    }
    String p = irPath(n)
    if expected == "Type" || expected == "TypeRef" {
        return new IrValue("type", p)
    }
    return new IrValue("enum", p)
}

IrValue irDefault(AstNode field, String type) {
    if field.kids.length() == 0 { return new IrValue("null", "") }
    return irValue(field.kids.get(0), type)
}

List<String> irTargetsOf(AstNode decl) {
    List<String> out = []
    Bool has = false
    Int i = 0
    while i < decl.annotations.length() {
        AstNode u = decl.annotations.get(i)
        if a8SimpleName(u.text) == "Target" {
            has = true
            Int j = 0
            while j < u.kids.length() {
                AstNode arg = u.kids.get(j)
                if arg.kids.length() > 0 { out.push(a8SimpleName(irPath(arg.kids.get(0)))) }
                j = j + 1
            }
        }
        i = i + 1
    }
    if !has { return irDeclTargets() }
    return out
}

String irRetentionOf(AstNode decl) {
    Int i = 0
    while i < decl.annotations.length() {
        AstNode u = decl.annotations.get(i)
        if a8SimpleName(u.text) == "Retention" && u.kids.length() > 0 && u.kids.get(0).kids.length() > 0 {
            return a8SimpleName(irPath(u.kids.get(0).kids.get(0)))
        }
        i = i + 1
    }
    return "Binary"
}

Bool irRepeatableOf(AstNode decl) {
    Int i = 0
    while i < decl.annotations.length() {
        if a8SimpleName(decl.annotations.get(i).text) == "Repeatable" { return true }
        i = i + 1
    }
    return false
}

String irOwnerPackage(AstNode n) { return declPackageOf(n) }

String irQualified(AstNode n) {
    String p = declPackageOf(n)
    if p == "" { return n.text }
    return p + "." + n.text
}

List<IrField> irDeclFields(AstNode decl) {
    List<IrField> out = []
    Int i = 0
    while i < decl.kids.length() {
        AstNode f = decl.kids.get(i)
        if f.kind == "AnnotationField" {
            List<String> parts = f.text.split(" ")
            String fn = f.text
            String ft = ""
            if parts.length() >= 2 { ft = parts.get(0); fn = parts.get(1) }
            out.push(new IrField(fn, ft, f.kids.length() == 0, irDefault(f, ft)))
        }
        i = i + 1
    }
    return out
}

String irTypeName(String ty, String pkg) {
    if ty == "" || ty.indexOf(".") >= 0 || ty.indexOf("<") >= 0 { return ty }
    if ty == "String" || ty == "Int" || ty == "Long" || ty == "Double" || ty == "Float" ||
       ty == "Bool" || ty == "Char" || ty == "Bytes" || ty == "List" || ty == "Map" ||
       ty == "Set" || ty == "Result" || ty == "Error" || ty == "Unit" || ty == "Void" ||
       ty == "Any" || ty == "Int128" || ty == "Type" || ty == "TypeRef" { return ty }
    AstNode d = a8FindClassIn(globalAnnotationProgram, ty)
    if d.kind != "None" { return pkg + "." + ty }
    Int i = 0
    while i < globalAnnotationProgram.kids.length() {
        AstNode n = globalAnnotationProgram.kids.get(i)
        if (n.kind == "Enum" || n.kind == "Protocol") && n.text == ty { return pkg + "." + ty }
        i = i + 1
    }
    return ty
}

List<IrParam> irParamsOf(AstNode n, String pkg) {
    List<IrParam> out = []
    Int i = 0
    while i < n.kids.length() {
        AstNode k = n.kids.get(i)
        if k.kind == "Param" {
            List<String> parts = k.text.split(" ")
            String ty = k.text
            String name = k.text
            if parts.length() >= 2 { ty = parts.get(0); name = parts.get(1) }
            out.push(new IrParam(name, irTypeName(ty, pkg)))
        }
        i = i + 1
    }
    return out
}

List<IrFieldSym> irFieldSymbols(AstNode n, String pkg) {
    List<IrFieldSym> out = []
    Int i = 0
    while i < n.kids.length() {
        AstNode f = n.kids.get(i)
        if f.kind == "Field" || f.kind == "AnnotationField" {
            List<String> parts = f.text.split(" ")
            String ty = f.text
            String name = f.text
            if parts.length() >= 2 { ty = parts.get(0); name = parts.get(1) }
            Bool st = false
            Int j = 0
            while j < f.kids.length() {
                if f.kids.get(j).kind == "Static" { st = true }
                j = j + 1
            }
            out.push(new IrFieldSym(name, irTypeName(ty, pkg), f.isFinalField, st, "unknown", f.line, f.col))
        }
        i = i + 1
    }
    return out
}

List<IrMethodSym> irMethodSymbols(AstNode n, String pkg) {
    List<IrMethodSym> out = []
    Int i = 0
    while i < n.kids.length() {
        AstNode m = n.kids.get(i)
        if m.kind == "Method" {
            String ret = "Unit"
            Bool st = false
            Int j = 0
            while j < m.kids.length() {
                if m.kids.get(j).kind == "Ret" { ret = m.kids.get(j).text }
                if m.kids.get(j).kind == "Static" { st = true }
                j = j + 1
            }
            out.push(new IrMethodSym(m.text, irTypeName(ret, pkg), irParamsOf(m, pkg), st, "unknown", m.line, m.col))
        }
        i = i + 1
    }
    return out
}

List<IrCtorSym> irCtorSymbols(AstNode n, String pkg) {
    List<IrCtorSym> out = []
    Int i = 0
    while i < n.kids.length() {
        AstNode c = n.kids.get(i)
        if c.kind == "Ctor" {
            out.push(new IrCtorSym(irParamsOf(c, pkg), "unknown", c.line, c.col))
        }
        i = i + 1
    }
    return out
}

List<String> irEnumItems(AstNode n) {
    List<String> out = []
    Int i = 0
    while i < n.kids.length() {
        if n.kids.get(i).kind == "EnumItem" { out.push(n.kids.get(i).text) }
        i = i + 1
    }
    return out
}

List<String> irTypeParamsOf(AstNode n) {
    List<String> out = []
    Int i = 0
    while i < n.kids.length() {
        AstNode k = n.kids.get(i)
        if k.kind == "TypeParams" {
            Int j = 0
            while j < k.kids.length() {
                if k.kids.get(j).kind == "TypeParam" { out.push(k.kids.get(j).text) }
                j = j + 1
            }
        }
        i = i + 1
    }
    return out
}

Void irTypeSymbols(AstNode program, List<IrTypeSym> out) {
    Int i = 0
    while i < program.kids.length() {
        AstNode n = program.kids.get(i)
        if n.kind == "Class" || n.kind == "Struct" || n.kind == "Enum" ||
           n.kind == "Protocol" || n.kind == "AnnotationDecl" {
            String pkg = irOwnerPackage(n)
            String full = n.text
            if pkg != "" { full = pkg + "." + n.text }
            String kindName = n.kind
            if n.kind == "AnnotationDecl" { kindName = "Annotation" }
            String base = ""
            List<String> impls = []
            Int j = 0
            while j < n.kids.length() {
                if n.kids.get(j).kind == "Base" { base = irTypeName(n.kids.get(j).text, pkg) }
                if n.kids.get(j).kind == "Implements" { impls.push(irTypeName(n.kids.get(j).text, pkg)) }
                j = j + 1
            }
            out.push(new IrTypeSym(kindName, full, pkg, n.text, irTypeParamsOf(n), base, impls,
                irFieldSymbols(n, pkg), irMethodSymbols(n, pkg), irCtorSymbols(n, pkg),
                irEnumItems(n), n.line, n.col))
        }
        i = i + 1
    }
}

AnnotationIR buildAnnotationIR(AstNode program) {
    globalAnnotationProgram = program
    AnnotationIR ir = new AnnotationIR()
    Int i = 0
    while i < program.kids.length() {
        AstNode n = program.kids.get(i)
        if n.kind == "AnnotationDecl" {
            String pkg = irOwnerPackage(n)
            String full = n.text
            if pkg != "" { full = pkg + "." + n.text }
            ir.declarations.push(new IrDecl(full, pkg, n.text, irTargetsOf(n),
                irRetentionOf(n), irRepeatableOf(n), irDeclFields(n), n.line, n.col, pkg, 2))
        }
        i = i + 1
    }
    irCollectProgramUses(program, ir.uses)
    irTypeSymbols(program, ir.types)
    return ir
}

AstNode globalAnnotationProgram = new AstNode("Program", "", 1, 1)

String irMemberTarget(String owner, String name, List<AstNode> params) {
    String pt = ""
    Int i = 0
    while i < params.length() {
        List<String> parts = params.get(i).text.split(" ")
        if parts.length() >= 1 {
            if pt != "" { pt = pt + "," }
            pt = pt + parts.get(0)
        }
        i = i + 1
    }
    return owner + "#" + name + "(" + pt + ")"
}

Void irAddUses(List<AstNode> uses, String target, String targetName, List<IrUse> out) {
    Int i = 0
    while i < uses.length() {
        AstNode u = uses.get(i)
        String un = u.text
        if u.resolvedAnnotationName != "" { un = u.resolvedAnnotationName }
        AstNode d = irFindDecl(globalAnnotationProgram, un)
        List<String> fts = irFieldTypes(d)
        List<IrValue> args = []
        Int j = 0
        while j < u.kids.length() {
            AstNode arg = u.kids.get(j)
            if arg.kids.length() > 0 {
                String et = ""
                if j < fts.length() { et = fts.get(j) }
                args.push(irValue(arg.kids.get(0), et))
            }
            j = j + 1
        }
        Int repeat = 1
        Int k = 0
        while k < i {
            if uses.get(k).text == u.text { repeat = repeat + 1 }
            k = k + 1
        }
        out.push(new IrUse(u.text, un, target, targetName, args, u.line, u.col, repeat))
        i = i + 1
    }
}

Void irCollectLocals(AstNode n, String methodTarget, List<IrUse> out) {
    if n.kind == "Local" && n.typeAnnotations.length() > 0 {
        List<String> parts = n.text.split(" ")
        if parts.length() >= 2 {
            irAddUses(n.typeAnnotations, "TypeUse", methodTarget + "#local:" + parts.get(1), out)
        }
    }
    Int i = 0
    while i < n.kids.length() {
        irCollectLocals(n.kids.get(i), methodTarget, out)
        i = i + 1
    }
}

Void irCollectClassUses(AstNode cls, List<IrUse> out) {
    String owner = irQualified(cls)
    String pkg = irOwnerPackage(cls)
    irAddUses(cls.annotations, "Type", owner, out)
    Int i = 0
    while i < cls.kids.length() {
        AstNode k = cls.kids.get(i)
        if k.kind == "TypeParams" {
            Int j = 0
            while j < k.kids.length() {
                if k.kids.get(j).kind == "TypeParam" {
                    irAddUses(k.kids.get(j).annotations, "TypeParameter", owner + "#" + k.kids.get(j).text, out)
                }
                j = j + 1
            }
        }
        if k.kind == "Field" {
            List<String> fp = k.text.split(" ")
            String fn = k.text
            if fp.length() >= 2 { fn = fp.get(1) }
            irAddUses(k.annotations, "Field", owner + "#" + fn, out)
            irAddUses(k.typeAnnotations, "TypeUse", owner + "#" + fn, out)
        }
        if k.kind == "Method" {
            List<AstNode> ps = []
            Int pi = 0
            while pi < k.kids.length() {
                if k.kids.get(pi).kind == "Param" { ps.push(k.kids.get(pi)) }
                pi = pi + 1
            }
            String mt = irMemberTarget(owner, k.text, ps)
            irAddUses(k.annotations, "Method", mt, out)
            irAddUses(k.typeAnnotations, "TypeUse", mt + "#return", out)
            pi = 0
            while pi < ps.length() {
                irAddUses(ps.get(pi).annotations, "Parameter", mt + "#" + str(pi), out)
                irAddUses(ps.get(pi).typeAnnotations, "TypeUse", mt + "#" + str(pi), out)
                pi = pi + 1
            }
            irCollectLocals(k, mt, out)
        }
        if k.kind == "Ctor" {
            List<AstNode> ps = []
            Int pi = 0
            while pi < k.kids.length() {
                if k.kids.get(pi).kind == "Param" { ps.push(k.kids.get(pi)) }
                pi = pi + 1
            }
            String mt = irMemberTarget(owner, "<init>", ps)
            irAddUses(k.annotations, "Constructor", mt, out)
            pi = 0
            while pi < ps.length() {
                irAddUses(ps.get(pi).annotations, "Parameter", mt + "#" + str(pi), out)
                irAddUses(ps.get(pi).typeAnnotations, "TypeUse", mt + "#" + str(pi), out)
                pi = pi + 1
            }
            irCollectLocals(k, mt, out)
        }
        if k.kind == "Deinit" {
            String mt = owner + "#deinit()"
            irAddUses(k.annotations, "Deinit", mt, out)
            irCollectLocals(k, mt, out)
        }
        if k.kind == "EnumItem" {
            irAddUses(k.annotations, "EnumItem", owner + "#" + k.text, out)
        }
        i = i + 1
    }
}

Void irCollectProgramUses(AstNode program, List<IrUse> out) {
    String pkg = packageNameOf(program)
    Int i = 0
    while i < program.kids.length() {
        AstNode n = program.kids.get(i)
        if n.kind == "Package" {
            irAddUses(n.annotations, "Package", n.text, out)
        }
        if n.kind == "AnnotationDecl" {
            String p = irOwnerPackage(n)
            String full = n.text
            if p != "" { full = p + "." + n.text }
            irAddUses(n.annotations, "Annotation", full, out)
        }
        if n.kind == "Class" || n.kind == "Struct" {
            irCollectClassUses(n, out)
        }
        if n.kind == "Enum" {
            String owner = irQualified(n)
            irAddUses(n.annotations, "Type", owner, out)
            Int j = 0
            while j < n.kids.length() {
                if n.kids.get(j).kind == "EnumItem" {
                    irAddUses(n.kids.get(j).annotations, "EnumItem", owner + "#" + n.kids.get(j).text, out)
                }
                j = j + 1
            }
        }
        if n.kind == "Protocol" {
            String owner = irQualified(n)
            irAddUses(n.annotations, "Type", owner, out)
            Int j = 0
            while j < n.kids.length() {
                AstNode sig = n.kids.get(j)
                if sig.kind == "Sig" {
                    List<AstNode> ps = []
                    Int pi = 0
                    while pi < sig.kids.length() {
                        if sig.kids.get(pi).kind == "Param" { ps.push(sig.kids.get(pi)) }
                        pi = pi + 1
                    }
                    irAddUses(sig.annotations, "Method", irMemberTarget(owner, sig.text, ps), out)
                }
                j = j + 1
            }
        }
        if n.kind == "Func" {
            List<AstNode> ps = []
            Int pi = 0
            while pi < n.kids.length() {
                if n.kids.get(pi).kind == "Param" { ps.push(n.kids.get(pi)) }
                pi = pi + 1
            }
            String mt = irMemberTarget(pkg, n.text, ps)
            irAddUses(n.annotations, "Method", mt, out)
            irAddUses(n.typeAnnotations, "TypeUse", mt + "#return", out)
            pi = 0
            while pi < ps.length() {
                irAddUses(ps.get(pi).annotations, "Parameter", mt + "#" + str(pi), out)
                irAddUses(ps.get(pi).typeAnnotations, "TypeUse", mt + "#" + str(pi), out)
                pi = pi + 1
            }
            irCollectLocals(n, mt, out)
        }
        i = i + 1
    }
}

static AstNode loadProgram(String entry, String root) {
    String src = readFile(entry)
    if src.length() == 0 {
        print("mini: cannot read input or input is empty")
        return new AstNode("Program", "", 1, 1)
    }
    Parser p = new Parser(lex(src))
    AstNode program = p.parse()
    if p.hasError() {
        print(entry + ":" + str(p.errorLine) + ":" + str(p.errorCol) + ": " + p.error)
        return new AstNode("Program", "", 1, 1)
    }
    loadedFiles.push(entry)
    rootPackageName = packageNameOf(program)
    Int ri = 0
    while ri < program.kids.length() {
        AstNode rn = program.kids.get(ri)
        if rn.kind == "Import" {
            unitImportOwners.push(rootPackageName)
            unitImportPkgs.push(rn.text)
        }
        if rn.kind != "Package" && rn.kind != "Import" { rn.packageName = rootPackageName }
        ri = ri + 1
    }
    loadRoot = root
    loadBaseDir = dirName(entry)
    if entry.indexOf("/xdk/") >= 0 {
        loadSiblings(entry, program)
    }
    Int i = 0
    while i < program.kids.length() {
        AstNode imp = program.kids.get(i)
        if imp.kind == "Import" {
            String rel = xdkFile(imp.text)
            String path = ""
            if rel != "" {
                path = root + "/" + rel
            } else {
                path = localImportFile(imp.text)
                if path == "" {
                    print("mini: unsupported import: " + imp.text)
                    return program
                }
            }
            // 完整 Sys 模式把 Resource.x 子单元一并装载；base 模式保留同名精简面。
            if xdkFullSource && (imp.text == "xdk.sys" || imp.text.startsWith("xdk.sys.")) {
                loadUnit(root + "/io/resource/Resource.x", program)
            }
            if loaded(path) {
                i = i + 1
                continue
            }
            loadUnit(path, program)
        }
        i = i + 1
    }
    splitTypeUseAnnotations(program)
    resolveAnnotationUses(program)
    annotationIRJson.push(buildAnnotationIR(program).json())
    if !expandA8Annotations(program) {
        print(entry + ":" + str(a8ErrorLine) + ":" + str(a8ErrorCol) + ": [" + a8ErrorCode + "] " + a8ErrorMessage)
        return new AstNode("Program", "", 1, 1)
    }
    Mono mono = new Mono(program)
    return mono.run()
}

static String argAfter(String[] args, String flag) {
    Int i = 0
    while i + 1 < args.length() {
        if args.get(i) == flag {
            return args.get(i + 1)
        }
        i = i + 1
    }
    return ""
}

static Bool hasArg(String[] args, String flag) {
    Int i = 0
    while i < args.length() {
        if args.get(i) == flag {
            return true
        }
        i = i + 1
    }
    return false
}

static Int main(String[] args) {
    if args.length() == 0 {
        return usage()
    }
    String cmd = args[0]
    String xdkRoot = argAfter(args, "--xdk-root")
    if xdkRoot == "" {
        xdkRoot = "src/xdk"
    }
    loadProject(argAfter(args, "--project-file"))
    xdkFullSource = hasArg(args, "--xdk-full")
    if cmd == "--version" {
        print("mini 1.0.0")
        return 0
    }
    if cmd == "--supports" {
        if args.length() < 2 {
            return 3
        }
        AstNode program = loadProgram(args[1], xdkRoot)
        if program.kids.length() == 0 {
            return 3
        }
        Checker c = new Checker(args[1], program)
        c.check()
        if c.hasError() {
            return 3
        }
        return 0
    }
    if cmd == "--check" {
        if args.length() < 2 {
            return usage()
        }
        String src = readFile(args[1])
        if src.length() == 0 {
            print("mini: cannot read input or input is empty")
            return 1
        }
        return dumpTokens(lex(src), args[1])
    }
    if cmd == "--ast" {
        if args.length() < 2 {
            return usage()
        }
        AstNode program = loadProgram(args[1], xdkRoot)
        if program.kids.length() == 0 {
            return 1
        }
        program.dump(0)
        return 0
    }
    if cmd == "--sema" {
        if args.length() < 2 {
            return usage()
        }
        AstNode program = loadProgram(args[1], xdkRoot)
        if program.kids.length() == 0 {
            return 1
        }
        Checker c = new Checker(args[1], program)
        c.check()
        Int wi = 0
        while wi < c.warnings.length() {
            AnnotationDiag d = c.warnings.get(wi)
            print(args[1] + ":" + str(d.line) + ":" + str(d.col) + ": warning [" + d.code + "] " + d.msg)
            wi = wi + 1
        }
        if c.hasError() {
            Int ei = 0
            while ei < c.errors.length() {
                AnnotationDiag d = c.errors.get(ei)
                print(args[1] + ":" + str(d.line) + ":" + str(d.col) + ": [" + d.code + "] " + d.msg)
                ei = ei + 1
            }
            return 1
        }
        print("sema ok")
        return 0
    }
    if cmd == "--dump-annotations" {
        if args.length() < 2 {
            return usage()
        }
        AstNode program = loadProgram(args[1], xdkRoot)
        if program.kids.length() == 0 || annotationIRJson.length() == 0 {
            return 1
        }
        print(annotationIRJson.get(annotationIRJson.length() - 1))
        return 0
    }
    if cmd == "--emit-c" {
        if args.length() < 2 {
            return usage()
        }
        AstNode program = loadProgram(args[1], xdkRoot)
        if program.kids.length() == 0 {
            return 1
        }
        Checker c = new Checker(args[1], program)
        c.check()
        while compilerWarnings.length() > 0 {
            compilerWarnings.remove(compilerWarnings.length() - 1)
        }
        Int wi = 0
        while wi < c.warnings.length() {
            AnnotationDiag d = c.warnings.get(wi)
            diagnoseRaw(args[1] + ":" + str(d.line) + ":" + str(d.col) + ": warning [" + d.code + "] " + d.msg)
            compilerWarnings.push("warning [" + d.code + "] " + d.msg)
            wi = wi + 1
        }
        if c.hasError() {
            // 语义错误必须是硬门：一条都不进 codegen。
            Int ei = 0
            while ei < c.errors.length() {
                AnnotationDiag d = c.errors.get(ei)
                print(args[1] + ":" + str(d.line) + ":" + str(d.col) + ": [" + d.code + "] " + d.msg)
                ei = ei + 1
            }
            return 1
        }
        CGen g = new CGen(program, ffiNames, ffiCNames, ffiRets, ffiParamSpecs, ffiErrParams, ffiErrRets)
        g.gen()
        if g.hasError() {
            print(args[1] + ": " + g.err)
            return 1
        }
        print(g.text())
        return 0
    }
    return usage()
}
