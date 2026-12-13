import Foundation
import Testing
@testable import UnderlayCore

private func solve(_ lines: String..., angle: AngleUnit = .radians) -> [LineResult] {
    var sheet = Worksheet()
    return sheet.solve(lines, angle: angle)
}

@Suite struct CalculatorWorksheetTests {
    // MARK: Kinds of line

    @Test func eachLineHasOneKind() {
        let results = solve("", "2+3", "a = 2", "b = 2a", "y = x^2 - 3", "f(x) = a sin(x)", "sin(x)", "(2, 3)", "(a, f(a))", "y = 5", "g(t) = t^2", "   ")
        #expect(results[0] == .empty)
        #expect(results[1].answer == 5)
        #expect(results[2].variable! == (2, true))
        #expect(results[3].variable! == (4, false))
        #expect(results[4].curve?.value(at: 3) == 6)
        #expect(results[5].curve?.value(at: 1) == 2 * sin(1))
        #expect(results[6].curve?.value(at: 1) == sin(1))
        #expect(results[7].point == GraphPoint(x: 2, y: 3))
        #expect(results[8].point == GraphPoint(x: 2, y: 2 * sin(2)))
        #expect(results[9].curve?.value(at: 100) == 5)
        #expect(results[10].curve?.value(at: 4) == 16)
        #expect(results[11] == .empty)
    }

    @Test func onlyAPlainNumberIsALiteral() {
        #expect(solve("a = -2.5")[0].variable! == (-2.5, true))
        #expect(solve("a=1e3")[0].variable! == (1000, true))
        #expect(solve("a = 1/2")[0].variable! == (0.5, false))
        #expect(solve("a = pi")[0].variable! == (.pi, false))
    }

    // MARK: Names

    @Test func orderDoesNotMatter() {
        let results = solve("f(a) + b", "b = 2a", "f(t) = t^2 + b", "a = 3")
        #expect(results[0].answer == 21)
        #expect(results[1].variable?.value == 6)
    }

    @Test func longNamesAndSubscripts() {
        #expect(solve("rate = 5", "2rate").last?.answer == 10)
        #expect(solve("x_1 = 4", "x_1^2 + 2x_1").last?.answer == 24)
        #expect(solve("v_max = 4", "v_max/2").last?.answer == 2)
        #expect(solve("a = 2", "x_1 = 4", "a x_1", "ax_1").suffix(2).map(\.answer) == [8, 8])
        #expect(solve("a = 2", "b = 3", "ab").last?.answer == 6)
        #expect(solve("a = 2", "b = 3", "ab = 10", "ab").last?.answer == 10)
        #expect(solve("area(r) = pi r^2", "area(2)").last?.answer == 4 * .pi)
        #expect(solve("a = 2", "A = 3", "a A").last?.answer == 6)
        #expect(solve("θ = 3", "2πθ").last?.answer == 6 * .pi)
        #expect(solve("a = 2", "xsin(x)", "axcosx")[1].curve?.value(at: 2) == 2 * sin(2))
        #expect(solve("a = 2", "xsin(x)", "axcosx")[2].curve?.value(at: 2) == 4 * cos(2))
    }

    @Test func functionsCanCallEachOther() {
        let results = solve("f(x) = x^2", "g(x) = f(x+1) - f(x)", "g(f(2))", "y = f(f(x))", "f(3)^2", "f^2(3)", "2f(3)", "f(2)f(3)", "f(2)(3)")
        #expect(results[2].answer == 9)
        #expect(results[3].curve?.value(at: 2) == 16)
        #expect(results.suffix(5).map(\.answer) == [81, 81, 18, 36, 12])
    }

    @Test func aParameterHidesAVariable() {
        #expect(solve("a = 100", "f(a) = a + 1", "f(2)").last?.answer == 3)
        #expect(solve("t(x) = x", "f(t) = t(2)", "f(5)").last?.answer == 10)
    }

    @Test func aVariableBeforeABracketMultiplies() {
        #expect(solve("a = 3", "a(2)").last?.answer == 6)
    }

    @Test func undefinedNamesOfferSliders() {
        let one = solve("2c")[0].error
        #expect(one?.message == "c is not defined. Add a line c = 1.")
        #expect(one?.undefined == ["c"])
        let two = solve("y = m x + b")[0].error
        #expect(two?.message == "m and b are not defined. Add a line for each, such as m = 1.")
        #expect(two?.undefined == ["m", "b"])
        #expect(solve("x_1 + 2")[0].error?.undefined == ["x_1"])
        let word = solve("cosine(x)")[0].error
        #expect(word?.message == "cosine is not defined.")
        #expect(word?.undefined == [])
        #expect(solve("sqr(4)")[0].error?.message == "sqr is not defined.")
        #expect(solve("g(2)")[0].error?.message == "g is not defined. Add a line such as g(x) = x^2 or g = 1.")
    }

    @Test func misusedNames() {
        #expect(solve("f(x) = x", "f + 1")[1].error?.message == "f needs a value, such as f(2).")
        #expect(solve("f(x) = x", "f(1, 2)")[1].error?.message == "f takes only one value.")
        #expect(solve("f(x) = x", "f^-1(2)")[1].error?.message == "f^-1 can be read in two ways. Write 1/f(…) instead.")
        #expect(solve("2y")[0].error?.message == "y can only be at the start, as in y = x^2.")
        #expect(solve("f(t) = t + x")[0].error?.message == "f uses t, so x has no value here.")
        #expect(solve("a = x^2")[0].error?.message == "To use x, write a(x) = …")
        #expect(solve("(x, 2)")[0].error?.message == "A point can't use x.")
        #expect(solve("f(x, z) = x")[0].error?.message == "A function can have only one letter in its brackets.")
        #expect(solve("f(2) = 3")[0].error?.message == "Write one letter in the brackets, as in f(x) = x^2.")
        #expect(solve("a = (1, 2)")[0].error?.message == "A point has to be alone on its line.")
    }

    @Test(arguments: ["e", "pi", "sin", "ans", "log", "of", "max", "π"])
    func builtInNamesCannotBeRedefined(name: String) {
        #expect(solve("\(name) = 2")[0].error?.message == "\(name) is built in. Use another name.")
        #expect(solve("f(\(name)) = 2")[0].error?.message == "\(name) is built in. Use another name.")
    }

    @Test func xIsTheGraphs() {
        #expect(solve("x = 2")[0].error?.message == "x is the graph's own letter. Use another name.")
        #expect(solve("x(t) = 2")[0].error?.message == "x is the graph's own letter. Use another name.")
        #expect(solve("y(x) = x^2")[0].curve?.value(at: 3) == 9)
    }

    @Test func aNameDefinedTwiceIsReportedOnBothLines() {
        let results = solve("a = 1", "a(x) = x", "a + 1", "b = 2")
        for index in 0...2 { #expect(results[index].error?.message == "a is defined on more than one line.") }
        #expect(results[3].variable?.value == 2)
        // y = … is a curve, not a name.
        #expect(solve("y = x", "y = 2x").allSatisfy { $0.curve != nil })
    }

    /// The habit from pocket calculators.
    @Test func aTrailingEqualsSignAsksForTheAnswer() {
        #expect(solve("2+3=", "ans*2 =", "7=", "sin(0) =").map(\.answer) == [5, 10, 7, 0])
        #expect(solve("f(x) = x^2", "f(3) =").last?.answer == 9)
        for text in ["a =", "a_1 =", "f(x) =", "y ="] { #expect(solve(text)[0].error?.message == "Something is missing after =.") }
        #expect(solve("a2 =")[0].error?.message == "A number in a name goes after _, as in a_2.")
        #expect(solve("=")[0].error != nil)
    }

    // MARK: Circles

    @Test func everyLineInACircleSaysSo() {
        let results = solve("a = b + 1", "b = c", "c = 2a", "a + 1", "d = 1")
        for index in 0...2 { #expect(results[index].error?.message == "a, b and c are defined by each other, in a circle.") }
        #expect(results[3].error?.message == "a has no value. See its line.")
        #expect(results[4].variable?.value == 1)
        #expect(solve("a = a + 1")[0].error?.message == "a is defined by itself.")
        #expect(solve("f(x) = g(x)", "g(x) = f(x)")[1].error?.message == "f and g are defined by each other, in a circle.")
        #expect(solve("f(x) = f(x-1)")[0].error?.message == "f is defined by itself.")
        #expect(solve("b = c", "c = ans")[1].error != nil)
    }

    @Test func aBrokenLineLeavesTheOthersAlone() {
        let results = solve("a = 2 +", "a + 1", "f(x) = (", "f(2)", "2+2")
        #expect(results[1].error?.message == "a has no value. See its line.")
        #expect(results[3].error?.message == "f has no value. See its line.")
        #expect(results[4].answer == 4)
    }

    @Test func undefinedValuesPassThrough() {
        let results = solve("a = 1/0", "a + 1", "(a, 2)")
        #expect(results[0].variable?.value.isNaN == true)
        #expect(results[1].answer?.isNaN == true)
        #expect(results[2].point?.x.isNaN == true)
    }

    // MARK: ans

    @Test func ansIsTheAnswerAbove() {
        #expect(solve("2+3", "ans*2", "ans+1").map(\.answer) == [5, 10, 11])
        #expect(solve("2+3", "", "y = x", "a = 7", "ans").last?.answer == 5) // a slider's line shows no answer
        #expect(solve("2+3", "b = 7+1", "ans").last?.answer == 8)
        #expect(solve("4", "y = ans x")[1].curve?.value(at: 2) == 8)
        #expect(solve("4", "2ans")[1].answer == 8)
        #expect(solve("ans + 1")[0].error?.message == "There is no answer above.")
        #expect(solve("5", "2+", "ans")[2].error?.message == "The line above has no answer.")
    }

    // MARK: Use while typing and dragging

    @Test func solvingAgainFollowsChanges() {
        var sheet = Worksheet()
        #expect(sheet.solve(["a = 1", "ab"], angle: .radians)[1].error?.undefined == ["b"])
        #expect(sheet.solve(["a = 2", "ab", "b = 3"], angle: .radians)[1].answer == 6)
        #expect(sheet.solve(["a = 2", "ab", "ab = 3"], angle: .radians)[1].answer == 3)
        #expect(sheet.solve(["a = 2", "a(3)", "a(x) = 3"], angle: .radians)[1].error != nil)
        #expect(sheet.solve(["a = 2", "a(3)"], angle: .radians)[1].answer == 6)
        #expect(sheet.solve(["a(x) = x+1", "a(3)"], angle: .radians)[1].answer == 4)
        #expect(sheet.solve(["sin(90)"], angle: .degrees)[0].answer == 1)
        #expect(sheet.solve(["sin(90)"], angle: .radians)[0].answer == sin(90))
    }

    @Test func doublingFunctionsDoNotHang() {
        var lines = ["f_0(x) = x + 1"]
        for index in 1...40 { lines.append("f_\(index)(x) = f_\(index - 1)(f_\(index - 1)(x))") }
        var sheet = Worksheet()
        let results = sheet.solve(lines, angle: .radians)
        #expect(results[3].curve?.value(at: 0) == 8)
        #expect(results.contains { $0.error?.message == "This is too much to calculate." })
    }

    @Test func compiledCurvesFollowTheVariables() {
        var sheet = Worksheet()
        for a in [1.0, 2, 3] {
            let curve = sheet.solve(["y = a x^2 + sin(a)", "a = \(a)"], angle: .radians)[0].curve
            #expect(curve?.value(at: 2) == a * 4 + sin(a))
        }
    }

    /// Odd roots of negative numbers are real; the bottom of the fraction may come from a slider.
    @Test func oddRootsOfNegativeNumbers() {
        let curve = solve("y = x^(1/3)")[0].curve
        #expect(curve?.value(at: -27) == -3)
        #expect(curve?.value(at: 27) == 3)
        #expect(solve("n = 3", "x^(1/n)")[1].curve?.value(at: -8) == -2)
        #expect(solve("n = 4", "x^(1/n)")[1].curve?.value(at: -16).isNaN == true)
    }
}
