import BubwordsCore
import Manifold3D

/// Векторы `BubwordsCore` отвечают протоколам Manifold, поэтому в геометрии
/// используются те же `Vec2`/`Vec3`, что и во всём приложении.
///
/// `Vec2`/`Vec3` и протоколы `Manifold3D` находятся в разных модулях, но в
/// одном пакете, поэтому соответствие не считается «ретроактивным» и не
/// требует `@retroactive`.
extension Vec2: Vector2 {}

extension Vec3: Vector3 {}
